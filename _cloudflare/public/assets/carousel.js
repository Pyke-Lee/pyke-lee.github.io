// 같은 회차의 영상을 옆으로 넘깁니다. 넘기는 동작은 브라우저 스크롤이 맡고, 여기서는 버튼과 재생만 처리합니다.
document.querySelectorAll('.carousel').forEach((carousel) => {
  const track = carousel.querySelector('.carousel-track');
  const slides = [...track.children];
  const [previous, next] = carousel.querySelectorAll('[data-step]');
  const count = carousel.querySelector('.carousel-count');
  const covers = slides.map((slide) => slide.querySelector('.video-cover'));
  let current = 0;

  function stop(index) {
    slides[index].querySelector('iframe')?.replaceWith(covers[index]);
  }

  function update() {
    const index = Math.round(track.scrollLeft / track.clientWidth);
    if (index !== current) stop(current);
    current = index;
    count.textContent = `${index + 1} / ${slides.length}`;
    previous.disabled = index === 0;
    next.disabled = index === slides.length - 1;
  }

  covers.forEach((cover) => {
    cover.addEventListener('click', (e) => {
      if (e.ctrlKey || e.metaKey || e.shiftKey) return;
      e.preventDefault();
      const player = document.createElement('iframe');
      player.src = `https://www.youtube-nocookie.com/embed/${encodeURIComponent(cover.dataset.youtube)}?rel=0&autoplay=1`;
      player.title = cover.dataset.title;
      player.allow = 'accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share';
      player.allowFullscreen = true;
      cover.replaceWith(player);
      player.focus();
    });
  });

  [previous, next].forEach((button) => {
    button.addEventListener('click', () => {
      const index = Math.min(slides.length - 1, Math.max(0, current + Number(button.dataset.step)));
      const smooth = !matchMedia('(prefers-reduced-motion: reduce)').matches;
      track.scrollTo({ left: index * track.clientWidth, behavior: smooth ? 'smooth' : 'instant' });
    });
  });

  let frame;
  track.addEventListener('scroll', () => {
    cancelAnimationFrame(frame);
    frame = requestAnimationFrame(update);
  }, { passive: true });
  new ResizeObserver(() => track.scrollTo({ left: current * track.clientWidth, behavior: 'instant' })).observe(track);

  carousel.querySelector('.carousel-nav').hidden = false;
  update();
});
