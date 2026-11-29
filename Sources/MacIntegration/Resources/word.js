// Native Microsoft Word adapter. Document paths and full text remain local.
function textValue(value) { return value == null ? "" : String(value); }
function paragraphStyle(paragraph) {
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
    const doc = word.documents.byName(String(active.name()));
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
        paragraphs.push({start, end, text: value, style: paragraphStyle(paragraph), alignment: paragraphAlignment(paragraph)});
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
        b.paragraphs.every((p, i) => p.alignment == null || p.alignment === a.paragraphs[i].alignment);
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

function apply(request) {
    const baseline = request.baseline;
    const current = capture(baseline.document);
    if (!sameBaseline(current, baseline)) throw Error("WORD_STALE");
    if (current.trackRevisions || current.protection !== "no document protection") throw Error("WORD_UNSUPPORTED");
    if (!request.proposal || request.proposal.edits.length !== 1) throw Error("WORD_UNSUPPORTED");
    const edit = request.proposal.edits[0];
    const operation = edit.operation === undefined ? "replaceText" : edit.operation;
    if (!["replaceText", "insertBefore", "insertAfter", "setAlignment"].includes(operation)) throw Error("WORD_UNSUPPORTED");
    const matches = current.paragraphs.filter(p => p.start === edit.paragraphStart);
    if (matches.length !== 1) throw Error("WORD_STALE");
    const paragraph = matches[0];
    if (!paragraph.text.endsWith("\r") || current.body.slice(paragraph.start, paragraph.end) !== paragraph.text) throw Error("WORD_STALE");
    const word = Application("com.microsoft.Word");
    const doc = word.documents.byName(String(word.activeDocument.name()));
    if (String(doc.posixFullName()) !== baseline.document) throw Error("WORD_STALE");
    const original = word.createRange(doc, {start: paragraph.start, end: paragraph.end});
    if (original.tables.length || original.fields.length || original.inlineShapes.length) throw Error("WORD_UNSUPPORTED");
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
