const english = new URLSearchParams(location.search).get('lang') === 'en';
const copy = {
  foreground:'Interface tour',foregroundMeta:'13 sec · Build 72',
  wordImage:"Find a Word image", wordImageMeta:"11 sec · Actual screenshots",
  word:"Edit a Word paragraph", wordMeta:"9 sec · Actual screenshots",
  skip:'Skip to video',source:'GitHub source',eyebrow:'Office Cursor · macOS preview 73',
  heading:'Press Tab to accept edits in Word and PowerPoint.',lead:'Office Cursor follows the foreground document from the menu bar. It reads the Word page containing the caret or the current PowerPoint slide, and searches for images when they can explain the content. Review suggestions at the lower left or keep typing to refresh them.',
  install:'Download for Apple Silicon',play:'Play demo',pause:'Pause video',native:'Earlier PowerPoint tour',nativeMeta:'24 sec · Actual screenshots',demo:'Full workflow replay',demoMeta:'74 sec · Five accepted edits',promo:'Project overview',promoMeta:'18 sec · Quick introduction',
  disclosure:'These tours use captures of real windows and model previews. The other clips show earlier versions.',
  download:'Download this video',next:'Try Office Cursor',nextBody:'Open a local DOCX or PPTX to review suggestions in your document. For a specific editing request, open the workspace from the menu bar.',guide:'User guide (Chinese)',editableSlide:'Download editable PPTX',wordVerification:'Word verification',verification:'PowerPoint verification',credits:'Sources and capture details',
  requirements:'Requires macOS 13+, the corresponding Office desktop app and a model connection. The download includes Python and Pillow. PowerPoint uses macOS Quick Look for page previews when LibreOffice is absent. The current preview package is not notarized by Apple.'
};
const clips = {
  foreground:{file:'foreground-72',poster:'foreground-72-poster.png',kind:['第 72 版 · 实际窗口截图','Build 72 · Actual window captures'],title:['文稿内预览、菜单栏与设置','In-document preview, menu bar and settings'],description:['在 Word 左下角核对标题改写，随后查看菜单栏用量面板和通用设置。','Review a suggested title in the lower-left corner of Word, then see the menu bar activity panel and General settings.']},
  'word-image':{file:'word-image',poster:'word-image-poster.jpg',kind:['真实窗口 · 截图剪辑','Real windows · Edited screenshots'],title:['在 Word 段落后插入配图','Find and insert a picture in Word'],description:['模型搜索光伏电站照片。核对图片与来源后采纳，照片会嵌入当前段落之后。','The model searches for a solar farm photo. Review its source and placement, then accept it into the open Word document.']},
  word:{file:'word-review',poster:'word-poster.png',kind:['真实窗口 · 截图剪辑','Real windows · Edited screenshots'],title:['在 Word 中改写一段文字','Revise a paragraph in Word'],description:['在 Office Cursor 核对修改前后的句子，点击采纳后在 Word 中查看结果。','Compare the two sentences in Office Cursor and see the accepted change in Word.']},
  native:{file:'native-walkthrough',poster:'native-poster.png',kind:['真实窗口 · 截图剪辑','Real windows · Edited screenshots'],title:['在 PowerPoint 中预览和采纳','Review and accept in PowerPoint'],description:['真实窗口展示自动搜图的建议、来源入口和采纳后的 PowerPoint。未上传参考图，原有流程图保持可编辑。','Actual windows show an automatically searched image, its source and the accepted PowerPoint result. No reference image was uploaded; the original process remained editable.']},
  demo:{file:'demo',poster:'poster.png',kind:['真实模型输出 · 预览回放','Real model output · Preview replay'],title:['五轮连续采纳，再按要求修改和配图','Five accepted edits, requested text changes and image search'],description:['从三个文字标签开始，连续采纳五轮建议，再演示明确修改要求和自主搜图。画面来自真实模型预览与经过验证的写入。','Start with three labels and follow five accepted suggestions, then a specific text request and autonomous image search. Frames come from real model previews and verified writes.']},
  promo:{file:'promo',poster:'poster.png',kind:['项目介绍 · 剪辑回放','Project overview · Edited replay'],title:['快速了解人机协作的节奏','A quick look at the collaboration'],description:['看 PowerPoint 连续完善流程图，再看 Word 改写段落、核对图片并嵌入正文。','Follow a PowerPoint diagram through successive edits, then review a paragraph change and embed a sourced photo in Word.']}
};
const player = document.querySelector('#player');
const play = document.querySelector('#play');
const status = document.querySelector('#playback-status');
let selected;
if (english) {
  document.documentElement.lang = 'en';
  document.title = 'Office Cursor · Workflow demos';
  document.querySelectorAll('[data-i18n]').forEach(el => { el.textContent = copy[el.dataset.i18n]; });
  document.querySelector('nav').setAttribute('aria-label','Page navigation');
  document.querySelector('#showcase').setAttribute('aria-label','Workflow demos');
  document.querySelector('#clip-picker').setAttribute('aria-label','Choose a demo');
  player.setAttribute('aria-label','Office Cursor workflow demo');
}
function updatePlayLabel() { play.textContent = player.paused ? (english ? copy.play : '播放演示') : (english ? copy.pause : '暂停播放'); }
function selectClip(key) {
  if (!Object.hasOwn(clips, key)) key = 'foreground';
  if (selected === key) return;
  selected = key;
  const clip = clips[key], locale = english ? 1 : 0;
  player.pause();
  player.poster = `media/${clip.poster}`;
  player.querySelector('source').src = `media/${clip.file}.mp4`;
  player.querySelector('track').src = `media/${clip.file}.vtt`;
  player.load();
  status.textContent = '';
  document.querySelector('#clip-kind').textContent = clip.kind[locale];
  document.querySelector('#clip-title').textContent = clip.title[locale];
  document.querySelector('#clip-description').textContent = clip.description[locale];
  document.querySelector('#video-download').href = `media/${clip.file}.mp4`;
  document.querySelectorAll('[data-clip]').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.clip === key)));
  const language = document.querySelector('#language');
  language.textContent = english ? '简体中文' : 'English';
  language.lang = english ? 'zh-CN' : 'en';
  language.href = `${english ? '?' : '?lang=en'}#${key}`;
  updatePlayLabel();
}
document.querySelectorAll('[data-clip]').forEach(button => button.addEventListener('click', () => {
  const key = button.dataset.clip;
  if (selected !== key) { history.pushState(null, '', `#${key}`); selectClip(key); }
}));
play.addEventListener('click', async () => {
  if (!player.paused) { player.pause(); return; }
  try {
    await player.play();
    status.textContent = '';
    player.scrollIntoView({block:'start',behavior:matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth'});
  }
  catch (error) {
    if (error.name !== 'AbortError') status.textContent = english ? 'Playback could not start. Try the video controls or download the MP4.' : '暂时无法播放，请使用视频内的播放按钮，或下载 MP4。';
  }
});
player.addEventListener('play', updatePlayLabel);
player.addEventListener('pause', updatePlayLabel);
player.addEventListener('ended', updatePlayLabel);
function showLoadError() { status.textContent = english ? 'Video could not load. Please retry or download the MP4.' : '视频加载失败，请重试或下载 MP4。'; }
player.addEventListener('error', showLoadError);
player.querySelector('source').addEventListener('error', showLoadError);
function followRoute() {
  const key = location.hash.slice(1);
  if (!key || Object.hasOwn(clips, key)) selectClip(key);
}
window.addEventListener('hashchange', followRoute);
window.addEventListener('popstate', followRoute);
selectClip(location.hash.slice(1));
