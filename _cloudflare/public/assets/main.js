(() => {
  const menu = document.getElementById('menu');
  const overlay = document.getElementById('overlay');
  const button = document.querySelector('button[aria-controls="menu"]');

  function setOpen(open) {
    menu.classList.toggle('open', open);
    overlay.classList.toggle('show', open);
    document.body.style.overflow = open ? 'hidden' : '';
    button.setAttribute('aria-expanded', String(open));
    if (open) {
      const title = menu.querySelector('.menu-title');
      title.setAttribute('tabindex', '-1');
      title.focus();
    }
  }

  document.querySelectorAll('[data-menu-toggle]').forEach((el) => {
    el.addEventListener('click', () => setOpen(!menu.classList.contains('open')));
  });
  window.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && menu.classList.contains('open')) setOpen(false);
  });
})();
