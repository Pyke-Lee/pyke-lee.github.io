// 미리보기가 새로 그려져도 보던 위치를 유지합니다.
addEventListener('scroll', () => parent.postMessage({ scrollY }, '*'), { passive: true });
addEventListener('message', (e) => {
  if (e.source === parent && typeof e.data?.scrollY === 'number') scrollTo(0, e.data.scrollY);
});
