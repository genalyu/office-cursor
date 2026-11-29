// Native Microsoft Word adapter. Document paths and full text remain local.
function textValue(value) { return value == null ? "" : String(value); }
function paragraphStyle(paragraph) {
    // Resolve the property on the paragraph. The detached style reference
    // returned for a selection range can have an invalid Word collection parent.
    try {
        const name = paragraph.style.nameLocal();
        if (typeof name === "string" && name.length) return name;
    } catch (_) {}
    const value = paragraph.style();
    return typeof value === "string" && value !== "null" && value.length ? value : null;
}
const wordAlignments = {
    left: "align paragraph left", center: "align paragraph center", right: "align paragraph right",
    justified: "align paragraph justify", distributed: "align paragraph distribute"
};
function paragraphAlignment(paragraph) {
    const native = String(paragraph.alignment());
    return Object.keys(wordAlignments).find(key => wordAlignments[key] === native) || null;
}
function paragraphOutlineLevel(paragraph) {
    let value;
    try { value = String(paragraph.outlineLevel()); } catch (_) { return null; }
    if (value === "outline level body text") return 0;
    const match = /^outline level([1-9])$/.exec(value);
    return match ? Number(match[1]) : null;
}
function sameDocument(path, expected) {
    if (path === expected) return true;
    ObjC.import("Foundation");
    const canonical = value => ObjC.unwrap($.NSURL.fileURLWithPath(value).URLByResolvingSymlinksInPath.standardizedURL.path);
    return canonical(path) === canonical(expected);
}
function capture(expectedDocument) {
    const word = Application("com.microsoft.Word");
    if (!word.running() || !word.documents.length) return null;
    const active = word.activeDocument;
    const document = String(active.posixFullName());
    if (!document.startsWith("/") || !document.toLowerCase().endsWith(".docx")) return null;
    if (expectedDocument && !sameDocument(document, expectedDocument)) throw Error("WORD_DOCUMENT_CHANGED");
    const doc = word.documents.byName(document);
    if (String(doc.posixFullName()) !== document) throw Error("WORD_DOCUMENT_CHANGED");
    const range = word.selection.textObject;
    if (String(range.storyType()) !== "main text story") throw Error("请将光标放在 Word 正文中。");
    const selectionStart = Number(range.startOfContent());
    const selectionEnd = Number(range.endOfContent());
    const body = textValue(doc.textObject.content());
    const selected = range.paragraphs;
    if (selected.length > 8) throw Error("请一次选择最多 8 个段落，再生成建议。");
    const paragraphs = [];
    for (let i = 0; i < selected.length; i++) {
        const paragraph = selected[i];
        const text = paragraph.textObject;
        const value = textValue(text.content());
        if (value.length > 12000) throw Error("当前段落过长，请先拆分段落再生成建议。");
        const start = Number(text.startOfContent()), end = Number(text.endOfContent());
        if (body.slice(start, end) !== value) throw Error("WORD_STALE");
        paragraphs.push({start, end, text: value, style: paragraphStyle(paragraph), alignment: paragraphAlignment(paragraph), outlineLevel: paragraphOutlineLevel(paragraph)});
    }
    const first = paragraphs[0], last = paragraphs[paragraphs.length - 1];
    if (!first || !last) return null;
    const contextBefore = first.start > 0
        ? textValue(word.createRange(doc, {start: Math.max(0, first.start - 2000), end: first.start}).content()) : "";
    const bodyEnd = Number(doc.textObject.endOfContent());
    const contextAfter = last.end < bodyEnd
        ? textValue(word.createRange(doc, {start: last.end, end: Math.min(bodyEnd, last.end + 2000)}).content()) : "";
    if (String(word.activeDocument.posixFullName()) !== document) throw Error("WORD_STALE");
    return {document, body, selectionStart, selectionEnd, paragraphs, contextBefore, contextAfter,
        trackRevisions: Boolean(doc.trackRevisions()), protection: String(doc.protectionType())};
}
function sameBaseline(a, b) {
    if (!a || !b || a.document !== b.document || a.body !== b.body ||
        a.selectionStart !== b.selectionStart || a.selectionEnd !== b.selectionEnd ||
        a.trackRevisions !== b.trackRevisions || a.protection !== b.protection) return false;
    const paragraphs = value => value.paragraphs.map(p => [p.start, p.end, p.text, p.style || null]);
    return JSON.stringify(paragraphs(a)) === JSON.stringify(paragraphs(b)) &&
        b.paragraphs.every((p, i) => (p.alignment == null || p.alignment === a.paragraphs[i].alignment) &&
            (p.outlineLevel == null || p.outlineLevel === a.paragraphs[i].outlineLevel));
}

function mutationRange(operation, edit, paragraph) {
    if (operation === "insertBefore") {
        return {start: paragraph.start, end: paragraph.start, replacement: edit.after + "\r"};
    }
    if (operation === "insertAfter") {
        const position = paragraph.end - 1;
        return {start: position, end: position, replacement: "\r" + edit.after};
    }
    // Replace only the changed span, retaining surrounding runs and paragraph mark.
    let prefix = 0, suffix = 0;
    while (prefix < edit.before.length && prefix < edit.after.length && edit.before[prefix] === edit.after[prefix]) prefix++;
    const splitPair = (value, index) => index > 0 && index < value.length &&
        /[\uD800-\uDBFF]/.test(value[index - 1]) && /[\uDC00-\uDFFF]/.test(value[index]);
    if (splitPair(edit.before, prefix) || splitPair(edit.after, prefix)) prefix--;
    while (suffix < edit.before.length - prefix && suffix < edit.after.length - prefix &&
        edit.before[edit.before.length - 1 - suffix] === edit.after[edit.after.length - 1 - suffix]) suffix++;
    if (splitPair(edit.before, edit.before.length - suffix) || splitPair(edit.after, edit.after.length - suffix)) suffix--;
    return {start: paragraph.start + prefix, end: paragraph.end - 1 - suffix, replacement: edit.after.slice(prefix, edit.after.length - suffix)};
}

// Word's standard open event grants access to this one generated file. Import its
// formatted range in one write so a failed import cannot leave an empty paragraph.
function inlineShapeInRange(doc, start, end) {
    // Word for Mac can return an empty range.inlineShapes collection even for
    // the range of a picture. The document collection exposes its actual anchor.
    for (let i = 0, count = doc.inlineShapes.length; i < count; i++) {
        const shape = doc.inlineShapes[i], range = shape.textObject;
        const position = Number(range.startOfContent());
        if (position >= start && position < end && String(range.storyType()) === "main text story") return shape;
    }
    return null;
}
function insertImage(word, doc, baseline, paragraph, image) {
    const path = image.path, name = path.split("/").pop();
    if (!/^office-image-[0-9A-F-]{36}\.docx$/i.test(name) || !path.startsWith("/") ||
        typeof image.description !== "string" || !image.description.length) throw Error("WORD_UNSUPPORTED");
    if (!sameBaseline(capture(baseline.document), baseline)) throw Error("WORD_STALE");
    const count = doc.inlineShapes.length;
    word.open(Path(path), {readOnly: true, addToRecentFiles: false});
    const fragment = word.documents.byName(path);
    try {
        if (!sameDocument(String(fragment.posixFullName()), path) || fragment.inlineShapes.length !== 1 ||
            String(fragment.inlineShapes[0].alternativeText()) !== image.description) throw Error("WORD_UNSUPPORTED");
        if (!sameDocument(String(word.activeDocument.posixFullName()), path)) throw Error("WORD_STALE");
        word.activateObject(doc);
        if (!sameBaseline(capture(baseline.document), baseline)) throw Error("WORD_STALE");
        const last = paragraph.end === baseline.body.length;
        const pos = last ? paragraph.end - 1 : paragraph.end;
        if (last) {
            // Word keeps its final paragraph mark. Clone that mark into the
            // private fragment so splitting a final heading retains its style.
            const originalMark = word.createRange(doc, {start: pos, end: paragraph.end});
            word.createRange(fragment, {start: 0, end: 1}).formattedText = originalMark;
        }
        const source = word.createRange(fragment, last ? {start: 0, end: 2} : {start: 1, end: 3});
        const added = textValue(source.content());
        const mark = textValue(fragment.inlineShapes[0].textObject.content());
        if (mark.length !== 1 || added !== (last ? "\r" + mark : mark + "\r")) throw Error("WORD_UNSUPPORTED");
        const target = word.createRange(doc, {start: pos, end: pos});
        if (!sameBaseline(capture(baseline.document), baseline)) throw Error("WORD_STALE");
        target.formattedText = source;
        const inserted = inlineShapeInRange(doc, pos + (last ? 1 : 0), pos + (last ? 2 : 1));
        if (doc.inlineShapes.length !== count + 1 || !inserted ||
            String(inserted.alternativeText()) !== image.description ||
            textValue(doc.textObject.content()) !== baseline.body.slice(0, pos) + added + baseline.body.slice(pos)) {
            throw Error("WORD_WRITE_UNCONFIRMED");
        }
        // Capture the verified result while the target is still active. Closing
        // a background Word window can select an unrelated document on macOS.
        try { const updated = capture(baseline.document); if (updated) return updated; } catch (_) {}
        throw Error("WORD_WRITE_UNCONFIRMED");
    } finally {
        if (fragment.exists() && sameDocument(String(fragment.posixFullName()), path)) {
            if (sameDocument(String(word.activeDocument.posixFullName()), baseline.document)) {
                word.activateObject(fragment);
            }
            fragment.close({saving: "no"});
        }
    }
}

function apply(request) {
    const baseline = request.baseline;
    const current = capture(baseline.document);
    if (!sameBaseline(current, baseline)) throw Error("WORD_STALE");
    if (current.trackRevisions || current.protection !== "no document protection") throw Error("WORD_UNSUPPORTED");
    if (!request.proposal || request.proposal.edits.length !== 1) throw Error("WORD_UNSUPPORTED");
    const edit = request.proposal.edits[0];
    const operation = edit.operation === undefined ? "replaceText" : edit.operation;
    if (!["replaceText", "insertBefore", "insertAfter", "setAlignment", "setHeadingLevel", "insertImageAfter"].includes(operation)) throw Error("WORD_UNSUPPORTED");
    const matches = current.paragraphs.filter(p => p.start === edit.paragraphStart);
    if (matches.length !== 1) throw Error("WORD_STALE");
    const paragraph = matches[0];
    if (!paragraph.text.endsWith("\r") || current.body.slice(paragraph.start, paragraph.end) !== paragraph.text) throw Error("WORD_STALE");
    const word = Application("com.microsoft.Word");
    const doc = word.documents.byName(baseline.document);
    if (String(doc.posixFullName()) !== baseline.document) throw Error("WORD_STALE");
    const original = word.createRange(doc, {start: paragraph.start, end: paragraph.end});
    if (original.tables.length || original.fields.length || original.inlineShapes.length || inlineShapeInRange(doc, paragraph.start, paragraph.end)) throw Error("WORD_UNSUPPORTED");
    if (operation === "insertImageAfter") {
        if (!request.image || paragraph.text.slice(0, -1) !== edit.before) throw Error("WORD_UNSUPPORTED");
        return insertImage(word, doc, baseline, paragraph, request.image);
    }
    if (operation === "setHeadingLevel") {
        if (!paragraph.style || paragraph.outlineLevel == null || edit.before !== String(paragraph.outlineLevel) ||
            typeof edit.after !== "string" || !/^[0-9]$/.test(edit.after) || edit.before === edit.after) throw Error("WORD_UNSUPPORTED");
        const level = Number(edit.after);
        // Word's stable built-in style IDs are -1 (Normal), -2 ... -10 (Heading 1 ... 9).
        const targetStyle = doc.wordStyles.byId(-1 - level).nameLocal();
        if (typeof targetStyle !== "string" || !targetStyle.length) throw Error("WORD_UNSUPPORTED");
        const target = word.createRange(doc, {start: paragraph.start, end: paragraph.start}).paragraphs[0];
        if (!sameBaseline(capture(baseline.document), baseline)) throw Error("WORD_STALE");
        target.style = level === 0 ? "style normal" : "style heading" + level;
        // Alignment can be inherited from the new style. Other selected paragraphs
        // must keep their styles, outline levels and alignment, and all text must match.
        const expected = Object.assign({}, current, {paragraphs: current.paragraphs.map(p =>
            p.start === paragraph.start ? Object.assign({}, p, {style: targetStyle, outlineLevel: level, alignment: null}) : p)});
        let result;
        try { result = capture(baseline.document); } catch (_) { throw Error("WORD_WRITE_UNCONFIRMED"); }
        if (!sameBaseline(result, expected)) throw Error("WORD_WRITE_UNCONFIRMED");
        return result;
    }
    if (operation === "setAlignment") {
        if (paragraph.alignment !== edit.before || !Object.prototype.hasOwnProperty.call(wordAlignments, edit.before) ||
            !Object.prototype.hasOwnProperty.call(wordAlignments, edit.after) || edit.before === edit.after) throw Error("WORD_UNSUPPORTED");
        // A collapsed range identifies exactly one paragraph, including an empty final paragraph.
        const target = word.createRange(doc, {start: paragraph.start, end: paragraph.start}).paragraphs[0];
        if (!sameBaseline(capture(baseline.document), baseline) || paragraphAlignment(target) !== edit.before) throw Error("WORD_STALE");
        target.alignment = wordAlignments[edit.after];
        const expected = Object.assign({}, current, {paragraphs: current.paragraphs.map(p =>
            p.start === paragraph.start ? Object.assign({}, p, {alignment: edit.after}) : p)});
        let result;
        try { result = capture(baseline.document); } catch (_) { throw Error("WORD_WRITE_UNCONFIRMED"); }
        if (!sameBaseline(result, expected)) throw Error("WORD_WRITE_UNCONFIRMED");
        return result;
    }
    if (paragraph.text.slice(0, -1) !== edit.before ||
        typeof edit.after !== "string" || edit.after.length > 12000 || /[\u0000-\u0008\u000a-\u001f\u0085\u2028\u2029]/.test(edit.after) ||
        (operation === "replaceText" ? edit.before === edit.after : !edit.after.trim())) throw Error("WORD_UNSUPPORTED");
    const {start, end, replacement} = mutationRange(operation, edit, paragraph);
    const target = word.createRange(doc, {start, end});
    if (textValue(target.content()) !== current.body.slice(start, end) ||
        !sameBaseline(capture(baseline.document), baseline)) throw Error("WORD_STALE");
    const expected = current.body.slice(0, start) + replacement + current.body.slice(end);
    target.content = replacement;
    let result;
    try { result = capture(baseline.document); } catch (_) { throw Error("WORD_WRITE_UNCONFIRMED"); }
    if (!result || result.document !== baseline.document || result.body !== expected) throw Error("WORD_WRITE_UNCONFIRMED");
    return result;
}
function run(argv) {
    if (argv.length === 1 && argv[0] === "document") {
        const app = Application("com.microsoft.Word");
        if (!app.running() || !app.documents.length) return "null";
        const path = String(app.activeDocument.posixFullName());
        return JSON.stringify(path.startsWith("/") && path.toLowerCase().endsWith(".docx") ? path : null);
    }
    if (!argv.length) return JSON.stringify(capture());
    if (argv.length === 2 && argv[0] === "capture") return JSON.stringify(capture(argv[1]));
    if (argv.length !== 2 || argv[0] !== "apply") throw Error("Unsupported Word adapter operation");
    ObjC.import("Foundation");
    const source = $.NSString.stringWithContentsOfFileEncodingError(argv[1], $.NSUTF8StringEncoding, null);
    return JSON.stringify(apply(JSON.parse(ObjC.unwrap(source))));
}
