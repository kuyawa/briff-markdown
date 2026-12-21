import DOMPurify from 'dompurify';
import { createMarkdownParser, MARKDOWN_ALLOWED_TAGS, MARKDOWN_ALLOWED_ATTRS } from './markdown-parser.js';

const parserCache = new Map();
function parserFor(prefix) {
  if (!parserCache.has(prefix)) parserCache.set(prefix, createMarkdownParser({ footnotePrefix: prefix }));
  return parserCache.get(prefix);
}

/**
 * Render partial Markdown for a streaming assistant bubble.
 * @param {string} source Markdown (possibly incomplete).
 * @param {string} footnotePrefix Prefix unique to this message.
 * @returns {string} sanitized HTML.
 */
export function renderMarkdownClient(source, footnotePrefix = 'fn-live-') {
  const html = parserFor(footnotePrefix).parse(String(source ?? ''));
  const clean = DOMPurify.sanitize(html, {
    ALLOWED_TAGS: MARKDOWN_ALLOWED_TAGS,
    ALLOWED_ATTR: MARKDOWN_ALLOWED_ATTRS,
    ALLOW_DATA_ATTR: false,
    ALLOW_ARIA_ATTR: true,
  });
  const template = document.createElement('template');
  template.innerHTML = clean;
  for (const link of template.content.querySelectorAll('a[href]')) {
    if (/^https?:/i.test(link.getAttribute('href') || '')) {
      link.setAttribute('target', '_blank');
      link.setAttribute('rel', 'noopener noreferrer nofollow');
    }
  }
  return template.innerHTML;
}

window.OzMarkdown = { render: renderMarkdownClient };
