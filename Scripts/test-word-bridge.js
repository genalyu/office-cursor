// Run after word.js in the same VM. This fixture mirrors Word's exclusive story end.
const assert = require("node:assert/strict");
const path = "/tmp/public.docx";
let body, anchor, writes, reads, alignments;
const doc = {
    inlineShapes: [],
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
        get paragraphs() { return [paragraphAt(start)]; },
        tables: [], fields: [], inlineShapes: []
    };
}
function paragraphAt(start) {
    return {textObject: range(start, body.indexOf("\r", start) + 1), style: () => "Normal",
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
        selection: {textObject: wordSelection}, createRange: (_, {start, end}) => range(start, end)};
}
const ObjC = {import() {}, unwrap: value => value};
const $ = {NSURL: {fileURLWithPath: path => ({URLByResolvingSymlinksInPath: {standardizedURL: {path}}})}};
function prepare(text, index) {
    body = text; anchor = index; reads = 0; writes = 0; alignments = new Map();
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
    const edit = {paragraphStart: index, before: baseline.paragraphs[0].text.slice(0, -1), after, operation};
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
