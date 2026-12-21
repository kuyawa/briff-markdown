(function () {
  'use strict';

  const root = document.getElementById('markdown-root');
  const emptyState = document.getElementById('empty-state');
  const scrollBehavior = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    ? 'auto'
    : 'smooth';

  const state = {
    baseURL: '',
    theme: 'dark',
    fontSize: 16,
    sequence: 0,
  };

  let mermaidQueue = Promise.resolve();

  const LANGUAGE_NAMES = {
    bash: 'Bash',
    c: 'C',
    cpp: 'C++',
    'c++': 'C++',
    css: 'CSS',
    dockerfile: 'Dockerfile',
    go: 'Go',
    html: 'HTML',
    java: 'Java',
    javascript: 'JavaScript',
    js: 'JavaScript',
    json: 'JSON',
    jsx: 'JSX',
    kotlin: 'Kotlin',
    markdown: 'Markdown',
    md: 'Markdown',
    plaintext: 'Plain text',
    py: 'Python',
    python: 'Python',
    rb: 'Ruby',
    ruby: 'Ruby',
    rust: 'Rust',
    sh: 'Shell',
    shell: 'Shell',
    sql: 'SQL',
    swift: 'Swift',
    text: 'Plain text',
    ts: 'TypeScript',
    tsx: 'TSX',
    typescript: 'TypeScript',
    xml: 'HTML',
    yaml: 'YAML',
    yml: 'YAML',
    zsh: 'Shell',
  };

  function post(message) {
    try {
      window.webkit.messageHandlers.preview.postMessage(message);
    } catch (_) {
      // Running in a plain browser while designing: native messages are optional.
    }
  }

  function reportError(message, detail) {
    post({
      type: 'error',
      message: String(message || 'Preview error'),
      detail: detail ? String(detail) : '',
    });
  }

  function normalizeBaseURL(value) {
    if (!value) return '';
    try {
      const url = new URL(String(value));
      if (url.protocol !== 'file:') return '';
      return url.href.endsWith('/') ? url.href : url.href + '/';
    } catch (_) {
      return '';
    }
  }

  function normalizeFontSize(value) {
    const parsed = Number(value);
    if (!Number.isFinite(parsed)) return 16;
    return Math.min(30, Math.max(12, Math.round(parsed)));
  }

  function languageLabel(language) {
    const key = String(language || '').trim().toLowerCase();
    if (!key) return 'Code';
    return LANGUAGE_NAMES[key] || key.toUpperCase();
  }

  function languageFromCode(code) {
    if (!code) return '';
    for (const className of code.classList) {
      const match = /^language-(.+)$/.exec(className);
      if (match) return match[1];
    }
    for (const className of code.classList) {
      if (className.startsWith('lang-')) return className.slice(5);
    }
    return '';
  }

  function resolveAgainstBase(raw) {
    if (!raw) return raw;
    try {
      return new URL(raw, state.baseURL || undefined).href;
    } catch (_) {
      return raw;
    }
  }

  function resolveImageSource(raw) {
    if (!raw) return raw;
    if (/^(?:https?:|data:image\/|blob:)/i.test(raw)) return raw;
    const resolved = resolveAgainstBase(raw);
    try {
      const url = new URL(resolved);
      if (url.protocol === 'file:') {
        // Serve local images through the app's own URL scheme handler. This
        // keeps WKWebView's file-origin restrictions out of the reading
        // experience and lets Swift confine reads to the document's folder.
        return 'inkfile://asset?path=' + encodeURIComponent(decodeURIComponent(url.pathname));
      }
    } catch (_) {
      // Fall through and let WebKit try the original value.
    }
    return resolved;
  }

  function slugify(value) {
    return String(value || '')
      .trim()
      .toLowerCase()
      .replace(/[^\p{L}\p{N}\s-]/gu, '')
      .replace(/\s+/g, '-')
      .replace(/-+/g, '-')
      .replace(/^-|-$/g, '') || 'section';
  }

  function decorateAnchors() {
    root.querySelectorAll('a[href]').forEach((anchor) => {
      const raw = anchor.getAttribute('href') || '';
      if (/^(?:https?:)?\/\//i.test(raw)) {
        anchor.setAttribute('target', '_blank');
        anchor.setAttribute('rel', 'noopener noreferrer nofollow');
      }
    });
  }

  function decorateHeadings() {
    const used = new Set(Array.from(root.querySelectorAll('[id]'), (node) => node.id));
    root.querySelectorAll('h1, h2, h3, h4, h5, h6').forEach((heading) => {
      if (heading.id) return;
      const base = slugify(heading.textContent);
      let candidate = base;
      let counter = 2;
      while (used.has(candidate)) {
        candidate = `${base}-${counter}`;
        counter += 1;
      }
      used.add(candidate);
      heading.id = candidate;
    });
  }

  function decorateTables() {
    root.querySelectorAll('table').forEach((table) => {
      if (table.parentElement && table.parentElement.classList.contains('table-wrap')) return;
      const wrap = document.createElement('div');
      wrap.className = 'table-wrap';
      wrap.setAttribute('role', 'region');
      wrap.setAttribute('aria-label', 'Table');
      wrap.tabIndex = 0;
      table.parentNode.insertBefore(wrap, table);
      wrap.appendChild(table);
    });
  }

  function decorateTaskLists() {
    root.querySelectorAll('input[type="checkbox"]').forEach((input) => {
      input.disabled = true;
      input.setAttribute('aria-label', input.checked ? 'Completed task' : 'Incomplete task');
      const item = input.closest('li');
      if (item) item.classList.add('task-list-item');
      const list = input.closest('ul, ol');
      if (list) list.classList.add('contains-task-list');
    });
  }

  function decorateImages() {
    root.querySelectorAll('img').forEach((image) => {
      const original = image.getAttribute('src') || '';
      image.dataset.originalSrc = original;
      image.setAttribute('src', resolveImageSource(original));
      image.setAttribute('loading', 'lazy');
      image.setAttribute('decoding', 'async');

      image.addEventListener('error', () => {
        if (!image.isConnected) return;
        image.classList.add('is-broken');
        const message = document.createElement('div');
        message.className = 'image-error';
        const title = image.getAttribute('alt') || original || 'image';
        message.textContent = 'Image unavailable · ' + title;
        const figure = image.closest('figure.md-figure');
        if (figure) {
          if (figure.querySelector('figcaption')) figure.querySelector('figcaption').remove();
          figure.replaceWith(message);
        } else {
          image.replaceWith(message);
        }
      });

      const parent = image.parentElement;
      const alt = image.getAttribute('alt') || '';
      const onlyChild = parent && parent.tagName === 'P'
        && Array.from(parent.childNodes).filter((node) => {
          return node !== image && !(node.nodeType === Node.TEXT_NODE && !node.textContent.trim());
        }).length === 0;
      if (onlyChild) {
        const figure = document.createElement('figure');
        figure.className = 'md-figure';
        parent.replaceWith(figure);
        figure.appendChild(image);
        if (alt) {
          const caption = document.createElement('figcaption');
          caption.textContent = alt;
          figure.appendChild(caption);
        }
      }
    });
  }

  function decorateCodeBlocks() {
    root.querySelectorAll('pre').forEach((pre) => {
      if (pre.classList.contains('mermaid')) return;
      if (pre.closest('.code-frame')) return;

      const code = pre.querySelector('code');
      const frame = document.createElement('div');
      frame.className = 'code-frame';

      const head = document.createElement('div');
      head.className = 'code-head';

      const label = document.createElement('span');
      label.className = 'code-lang';
      label.textContent = languageLabel(languageFromCode(code)) || 'Code';

      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'copy-code';
      button.setAttribute('data-copy-code', 'true');
      button.setAttribute('aria-label', 'Copy code');
      button.textContent = 'Copy';

      head.appendChild(label);
      head.appendChild(button);
      frame.appendChild(head);

      pre.parentNode.insertBefore(frame, pre);
      frame.appendChild(pre);
    });
  }

  function decorateMarkdown() {
    decorateAnchors();
    decorateHeadings();
    decorateTables();
    decorateTaskLists();
    decorateImages();
    decorateCodeBlocks();
  }

  function markMermaidError(block, detail) {
    if (!block || !block.isConnected) return;
    const source = block.dataset.originalSource || '';
    block.dataset.processed = 'true';
    block.classList.add('mermaid-error');
    block.replaceChildren();
    const title = document.createElement('strong');
    title.textContent = 'Diagram could not be rendered';
    block.appendChild(title);
    if (detail) {
      block.appendChild(document.createTextNode('\n' + detail));
    }
    if (source) {
      block.appendChild(document.createTextNode('\n\n' + source));
    }
  }

  async function renderMermaidBlocks(sequence) {
    const blocks = Array.from(root.querySelectorAll('pre.mermaid:not([data-processed])'));
    if (!blocks.length) return;

    blocks.forEach((block) => {
      block.dataset.originalSource = block.textContent || '';
    });

    if (!window.mermaid) {
      blocks.forEach((block) => markMermaidError(block, 'The diagram library did not load.'));
      return;
    }

    try {
      window.mermaid.initialize({
        startOnLoad: false,
        securityLevel: 'strict',
        theme: state.theme === 'dark' ? 'dark' : 'default',
        fontFamily: '-apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif',
      });
    } catch (error) {
      blocks.forEach((block) => markMermaidError(block, String(error.message || error)));
      return;
    }

    try {
      await window.mermaid.run({ nodes: blocks, suppressErrors: true });
    } catch (error) {
      // Mermaid can reject a batch because of one bad diagram. Mark only the
      // blocks that still lack an SVG, and leave successful diagrams alone.
      blocks.forEach((block) => {
        if (block.isConnected && !block.querySelector('svg')) {
          markMermaidError(block, String(error.message || error));
        }
      });
      return;
    }

    if (sequence !== state.sequence) return;
    blocks.forEach((block) => {
      if (!block.isConnected) return;
      if (!block.querySelector('svg')) {
        markMermaidError(block, 'Mermaid returned no diagram.');
      }
    });
  }

  function queueMermaid(sequence) {
    mermaidQueue = mermaidQueue
      .then(async () => {
        if (sequence !== state.sequence) return;
        await renderMermaidBlocks(sequence);
      })
      .catch((error) => {
        reportError('Mermaid rendering failed', error && (error.stack || error.message || error));
      });
  }

  function showEmptyState() {
    root.replaceChildren();
    root.hidden = true;
    emptyState.hidden = false;
  }

  function showRenderError(error) {
    root.hidden = false;
    emptyState.hidden = true;
    root.replaceChildren();
    const notice = document.createElement('div');
    notice.className = 'image-error';
    notice.textContent = 'This document could not be rendered. ' + String(error.message || error);
    root.appendChild(notice);
  }

  function render(source, options) {
    const settings = options || {};
    state.baseURL = normalizeBaseURL(settings.baseURL || '');
    state.theme = settings.theme === 'light' ? 'light' : 'dark';
    state.fontSize = normalizeFontSize(settings.fontSize);
    document.documentElement.dataset.theme = state.theme;
    document.documentElement.style.setProperty('--content-size', `${state.fontSize}px`);

    const text = String(source || '');
    const sequence = ++state.sequence;

    if (!text.trim()) {
      showEmptyState();
    } else {
      let html = '';
      try {
        if (!window.MDPreviewRenderer || typeof window.MDPreviewRenderer.render !== 'function') {
          throw new Error('The offline Markdown renderer is unavailable.');
        }
        html = window.MDPreviewRenderer.render(text);
      } catch (error) {
        showRenderError(error);
        reportError('Markdown rendering failed', error && (error.stack || error.message || error));
        post({ type: 'rendered', sequence, hasMermaid: false });
        if (settings.scrollToTop !== false) window.scrollTo(0, 0);
        return;
      }

      emptyState.hidden = true;
      root.hidden = false;
      root.innerHTML = html;
      decorateMarkdown();
      queueMermaid(sequence);
    }

    if (settings.scrollToTop !== false) window.scrollTo(0, 0);
    post({
      type: 'rendered',
      sequence,
      hasMermaid: root.querySelectorAll('pre.mermaid').length > 0,
    });
  }

  function setFontSize(value) {
    state.fontSize = normalizeFontSize(value);
    document.documentElement.style.setProperty('--content-size', `${state.fontSize}px`);
  }

  function scrollToAnchor(anchorId) {
    if (!anchorId) return;
    let target = document.getElementById(anchorId);
    if (!target) {
      try {
        target = document.getElementById(decodeURIComponent(anchorId));
      } catch (_) {
        target = null;
      }
    }
    if (!target) return;
    target.scrollIntoView({ behavior: scrollBehavior, block: 'center' });
    target.classList.add('is-flash');
    window.setTimeout(() => target.classList.remove('is-flash'), 1700);
  }

  root.addEventListener('click', (event) => {
    const copyButton = event.target.closest('button[data-copy-code]');
    if (copyButton) {
      event.preventDefault();
      const code = copyButton.closest('.code-frame')?.querySelector('pre code');
      post({ type: 'copy', text: code ? code.textContent : '' });
      copyButton.textContent = 'Copied';
      copyButton.classList.add('is-copied');
      window.clearTimeout(copyButton.copyResetTimer);
      copyButton.copyResetTimer = window.setTimeout(() => {
        if (!copyButton.isConnected) return;
        copyButton.textContent = 'Copy';
        copyButton.classList.remove('is-copied');
      }, 1500);
      return;
    }

    const anchor = event.target.closest('a[href]');
    if (!anchor) return;
    const href = anchor.getAttribute('href') || '';

    if (href.startsWith('#')) {
      event.preventDefault();
      scrollToAnchor(href.slice(1));
      return;
    }

    event.preventDefault();
    post({ type: 'open-link', href: resolveAgainstBase(href) });
  });

  root.addEventListener('auxclick', (event) => {
    if (event.button !== 1) return;
    const anchor = event.target.closest('a[href]');
    if (!anchor) return;
    const href = anchor.getAttribute('href') || '';
    if (href.startsWith('#')) return;
    event.preventDefault();
    post({ type: 'open-link', href: resolveAgainstBase(href) });
  });

  window.addEventListener('error', (event) => {
    reportError(event.message || 'Preview error', event.error && event.error.stack);
  });

  window.addEventListener('unhandledrejection', (event) => {
    const reason = event.reason;
    reportError('Preview error', reason && (reason.stack || reason.message || reason));
  });

  window.MarkdownPreviewAPI = {
    render,
    setFontSize,
    scrollToAnchor,
    scrollToTop: () => window.scrollTo(0, 0),
    getStatus: () => ({
      sequence: state.sequence,
      theme: state.theme,
      fontSize: state.fontSize,
      height: document.documentElement.scrollHeight,
      mermaidBlocks: root.querySelectorAll('pre.mermaid').length,
      renderedMath: root.querySelectorAll('.katex').length,
      headings: root.querySelectorAll('h1, h2, h3, h4, h5, h6').length,
    }),
  };

  post({ type: 'ready' });
})();
