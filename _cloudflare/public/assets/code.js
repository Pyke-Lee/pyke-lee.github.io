// 접힌 코드는 펼칠 때 색을 입혀서, 코드가 많은 페이지도 빨리 열리게 합니다.
(() => {
  if (!window.hljs) return;
  const highlight = (block) => {
    if (!block.classList.contains('hljs')) hljs.highlightElement(block);
  };
  document.querySelectorAll('.project-body pre code').forEach((block) => {
    const details = block.closest('details');
    if (!details || details.open) highlight(block);
    else details.addEventListener('toggle', () => highlight(block), { once: true });
  });
})();
