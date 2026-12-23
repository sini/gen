(function () {
  const SELECTOR = 'pre.mermaid svg';
  const states = new WeakMap();
  let active = null;

  function updateTransform(svg, state) {
    svg.style.transform = `translate(${state.panX}px, ${state.panY}px) scale(${state.scale})`;
  }

  window.addEventListener('mousemove', function (e) {
    if (!active) return;
    active.state.panX = e.clientX - active.startX;
    active.state.panY = e.clientY - active.startY;
    updateTransform(active.svg, active.state);
  });

  window.addEventListener('mouseup', function () {
    if (!active) return;
    active.svg.style.cursor = 'grab';
    active = null;
  });

  function attachAll() {
    document.querySelectorAll(SELECTOR).forEach(svgZoom);
  }

  function observeMermaid() {
    attachAll();
    const containers = document.querySelectorAll('pre.mermaid');
    if (containers.length === 0 || typeof MutationObserver === 'undefined') return;
    containers.forEach(function (pre) {
      const observer = new MutationObserver(attachAll);
      observer.observe(pre, { childList: true, subtree: true });
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', observeMermaid, { once: true });
  } else {
    observeMermaid();
  }
  document.addEventListener('astro:after-swap', observeMermaid);

  function svgZoom(svgContainer) {
    if (states.has(svgContainer)) return;
    const state = { panX: 0, panY: 0, scale: 1 };
    states.set(svgContainer, state);

    svgContainer.style.cursor = 'grab';

    svgContainer.addEventListener('mousedown', function (e) {
      if (e.button !== 0) return;
      e.preventDefault();
      active = {
        svg: svgContainer,
        state: state,
        startX: e.clientX - state.panX,
        startY: e.clientY - state.panY,
      };
      svgContainer.style.cursor = 'grabbing';
    });

    svgContainer.addEventListener('dblclick', function () {
      state.panX = 0;
      state.panY = 0;
      state.scale = 1;
      updateTransform(svgContainer, state);
    });

    svgContainer.addEventListener(
      'wheel',
      function (e) {
        if (!e.ctrlKey && !e.metaKey) return;
        e.preventDefault();
        const zoomAmount = 1.05;
        if (e.deltaY < 0) {
          state.scale = Math.min(5, state.scale * zoomAmount);
        } else {
          state.scale = Math.max(0.5, state.scale / zoomAmount);
        }
        updateTransform(svgContainer, state);
      },
      { passive: false }
    );
  }
})();
