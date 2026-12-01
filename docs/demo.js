const request = document.getElementById('request');
const statusLine = document.getElementById('status');

if (document.documentElement.lang === 'zh-CN' && new URLSearchParams(location.search).get('lang') === 'en') {
  location.replace('en.html' + location.hash);
}

document.getElementById('copy').addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText(request.value);
    statusLine.textContent = statusLine.dataset.success;
  } catch {
    request.hidden = false;
    request.focus();
    request.select();
    statusLine.textContent = statusLine.dataset.failure;
  }
});
