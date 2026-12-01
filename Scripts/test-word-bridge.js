// Run after word.js in the same VM. This fixture mirrors Word's exclusive story end.
const assert = require("node:assert/strict");
const path = "/tmp/public.docx";
let body, anchor, writes, reads, alignments, levels, pageStart, pageEnd, nextPageStart;
function localStyle(level) { return level ? "标题 " + level : "正文"; }
const doc = {
    inlineShapes: [], shapes: [],
    bookmarks: {byName: name => {
        assert.equal(name, "\\Page");
        return {startOfBookmark: () => pageStart, endOfBookmark: () => pageEnd ?? body.length - 1};
    }},
    wordStyles: {byId: id => ({nameLocal: () => localStyle(-1 - id)})},
    posixFullName: () => path, name: () => "public.docx",
    textObject: {content: () => { reads++; return body; }, endOfContent: () => body.length},
    trackRevisions: () => false, protectionType: () => "no document protection"
};
function range(start, end) {
    assert(start >= 0 && start <= end && end <= body.length && start < body.length);
    return {
        startOfContent: () => start, endOfContent: () => end,
        get content() { return () => body.slice(start, end); },
        set content(value) { body = body.slice(0, start) + value + body.slice(end); writes++; },
        get paragraphs() {
            const result = [];
            let pos = start === 0 ? 0 : body.lastIndexOf("\r", start - 1) + 1;
            do {
                result.push(paragraphAt(pos));
                pos = body.indexOf("\r", pos) + 1;
            } while (pos > 0 && pos < end);
            return result;
        },
        sections: [], footnotes: [], tables: [], fields: [], inlineShapes: []
    };
}
function paragraphAt(start) {
    return {textObject: range(start, body.indexOf("\r", start) + 1),
        get style() { return Object.assign(() => null, {nameLocal: () => localStyle(levels.get(start) || 0)}); },
        set style(value) {
            const level = value === "style normal" ? 0 : Number(/^style heading([1-9])$/.exec(value)[1]);
            levels.set(start, level); writes++;
        },
        outlineLevel: () => levels.get(start) ? "outline level" + levels.get(start) : "outline level body text",
        get alignment() { return () => alignments.get(start) || "align paragraph left"; },
        set alignment(value) { alignments.set(start, value); writes++; }};
}
const wordSelection = {
    storyType: () => "main text story", startOfContent: () => anchor, endOfContent: () => anchor,
    get paragraphs() {
        return [paragraphAt(anchor)];
    }
};
function Application() {
    return {running: () => true, documents: {length: 1, byName: () => doc}, activeDocument: doc,
        selection: {textObject: wordSelection}, getRangeInformation: ref => ref.startOfContent() >= nextPageStart ? "2" : "1", createRange: (_, {start, end}) => range(start, end)};
}
const ObjC = {import() {}, unwrap: value => value};
const $ = {NSURL: {fileURLWithPath: path => ({URLByResolvingSymlinksInPath: {standardizedURL: {path}}})}};
function prepare(text, index) {
    body = text; anchor = index; pageStart = 0; pageEnd = null; nextPageStart = Infinity; reads = 0; writes = 0; alignments = new Map(); levels = new Map();
}
for (const [initial, index, operation, after, expected] of [
    ["标题🌱\r正文\r", 0, "insertBefore", "前言", "前言\r标题🌱\r正文\r"],
    ["标题🌱\r正文\r", 0, "insertAfter", "过渡", "标题🌱\r过渡\r正文\r"],
    ["正文\r末段🌱\r", 3, "insertAfter", "结尾🌲", "正文\r末段🌱\r结尾🌲\r"],
    ["\r", 0, "insertAfter", "正文", "\r正文\r"],
    ["末段🌱\r", 0, undefined, "末段🌲", "末段🌲\r"]
]) {
    prepare(initial, index);
    const baseline = capture(path);
    const edit = {paragraphStart: index, before: baseline.paragraphs.find(p => p.start === index).text.slice(0, -1), after, operation};
    const request = {baseline, proposal: {edits: [edit]}};
    assert.equal(apply(request).body, expected);
    assert.throws(() => apply(request), /WORD_STALE/);
    assert.equal(writes, 1);
}
prepare("原段落\r", 0);
assert.throws(() => capture("/tmp/other.docx"), /WORD_DOCUMENT_CHANGED/);
assert.equal(reads, 0);
assert.equal(writes, 0);
console.log("Word bridge verified paragraph positions, end-of-story capture, legacy edits, stale replay and scoped reads");

prepare("Before\rTarget 🌱\rAfter\r", 7);
const alignmentBase = capture(path);
const change = {baseline: alignmentBase, proposal: {edits: [{operation: "setAlignment", paragraphStart: 7, before: "left", after: "center"}]}};
assert.equal(apply(change).body, alignmentBase.body);
assert.deepEqual([...alignments], [[7, "align paragraph center"]]);
assert.throws(() => apply(change), /WORD_STALE/);
assert.equal(writes, 1);
alignments.set(7, "align paragraph right");
assert.throws(() => apply(change), /WORD_STALE/);
assert.equal(writes, 1);

prepare("Earlier\rTarget 🌱\rLater\r", 8);
for (const level of [1, 2, 9, 0]) {
    const baseline = capture(path), target = baseline.paragraphs.find(p => p.start === 8);
    const request = {baseline, proposal: {edits: [{operation: "setHeadingLevel", paragraphStart: target.start,
        before: String(target.outlineLevel), after: String(level)}]}};
    const updated = apply(request);
    assert.equal(updated.body, baseline.body);
    assert.equal(updated.paragraphs.find(p => p.start === 8).style, localStyle(level));
    assert.equal(updated.paragraphs.find(p => p.start === 8).outlineLevel, level);
    assert.deepEqual([...levels.keys()], [8]);
    assert.throws(() => apply(request), /WORD_STALE/);
}
assert.equal(writes, 4);

prepare("Previous\rThe long paragraph continues on the next page.\rNext\r", 19);
pageStart = 13; pageEnd = 30;
const split = capture(path);
assert.deepEqual(split.paragraphs.map(p => p.text), [body.slice(13, 30)]);
assert(split.paragraphs[0].partial);
const fragment = {operation:"replaceText", paragraphStart:13, before:body.slice(13,30), after:"X".repeat(17)};
const outside = body.slice(0,13) + fragment.after + body.slice(30);
assert.throws(() => apply({baseline:split, proposal:{edits:[{...fragment,operation:"insertImageAfter"}]}}), /WORD_UNSUPPORTED/);
assert.equal(apply({baseline:split, proposal:{edits:[fragment]}}).body, outside);
prepare(Array.from({length:12}, (_, i) => "Note " + i + "\r").join("") + "Off page\r", 0);
pageEnd = body.indexOf("Off page");
const many = capture(path);
assert.equal(many.paragraphs.length, 12);
assert.throws(() => apply({baseline:many, proposal:{edits:[{operation:"replaceText",paragraphStart:pageEnd,before:"Off page",after:"X"}]}}), /WORD_STALE/);
console.log("Whole-page anchors, clipped cross-page text, no off-page writes and no eight-paragraph limit passed");

prepare("Page one\r\r", 0);
pageEnd = nextPageStart = body.length - 1;
assert.equal(capture(path).pageEnd, nextPageStart);
pageStart = anchor = nextPageStart;
assert.deepEqual(capture(path).paragraphs.map(p => p.text), ["\r"]);
assert.equal(rangeText({content: () => "Cell 1\r\u0007\r\u0007Below table\r"}), "Cell 1\u0007\u0007Below table\r");

prepare("Text\r/\rCaption\r", 0);
doc.inlineShapes.push({textObject: {startOfContent: () => 5, storyType: () => "main text story"},
    alternativeText: () => "Existing photo"});
const pictured = capture(path);
assert.deepEqual(pictured.paragraphs.map(p => p.readOnly), [false, true, false]);
assert.equal(pictured.visuals.length, 1);
assert.throws(() => apply({baseline: pictured, proposal: {edits: [
    {operation: "replaceText", paragraphStart: 5, before: "/", after: "x"}
]}}), /WORD_UNSUPPORTED/);
assert.equal(writes, 0);
