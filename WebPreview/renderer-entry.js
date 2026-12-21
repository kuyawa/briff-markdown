import DOMPurify from 'dompurify';
import {
  createMarkdownParser,
  MARKDOWN_ALLOWED_TAGS,
  MARKDOWN_ALLOWED_ATTRS,
} from './markdown-parser.js';

// One parser instance is enough for a document viewer: footnote IDs only have
// to be unique within the document currently on screen. The parser is the
// same Markdown pipeline, with full-document additions (images and task-list
// checkboxes).
const parser = createMarkdownParser({ footnotePrefix: 'fn-' });

function renderMarkdown(source) {
  const text = String(source ?? '');
  if (!text) return '';

  const raw = parser.parse(text);
  const clean = DOMPurify.sanitize(raw, {
    ALLOWED_TAGS: MARKDOWN_ALLOWED_TAGS,
    ALLOWED_ATTR: MARKDOWN_ALLOWED_ATTRS,
    ALLOW_DATA_ATTR: false,
    ALLOW_ARIA_ATTR: true,
    ALLOW_UNKNOWN_PROTOCOLS: false,
  });

  return clean;
}

window.MDPreviewRenderer = { render: renderMarkdown };
