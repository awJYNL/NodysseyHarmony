import { NodeSeekSite } from '../model/SiteConfig';
import {
  cloneInlineStyle,
  createEmptyRichNode,
  createLineBreakInline,
  createLinkInline,
  createStickerInline,
  createTextInline,
  defaultInlineStyle,
  InlineNode,
  InlineStyle,
  RichNode
} from '../model/RichNode';

/**
 * Pure-ArkTS Markdown (`breaks: true` dialect) → RichNode[] parser.
 * Used for Profile Readme, DM Markdown bubbles, and Composer live preview.
 */
export class MarkdownParser {
  static parse(markdown: string): RichNode[] {
    const normalized = markdown.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
    const lines = normalized.split('\n');
    const blocks: RichNode[] = [];
    let i = 0;

    while (i < lines.length) {
      const line = lines[i];
      const trimmed = line.trim();

      if (trimmed.length === 0) {
        i++;
        continue;
      }

      // Fenced code block ```lang
      if (trimmed.startsWith('```')) {
        const lang = trimmed.slice(3).trim();
        const codeLines: string[] = [];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.push(lines[i]);
          i++;
        }
        if (i < lines.length) {
          i++;
        }
        const cb = createEmptyRichNode('code_block');
        cb.language = lang;
        cb.code = codeLines.join('\n');
        blocks.push(cb);
        continue;
      }

      // Horizontal rule
      if (/^([-*_])\1{2,}$/.test(trimmed)) {
        blocks.push(createEmptyRichNode('divider'));
        i++;
        continue;
      }

      // Heading `# .. ######`
      const headingMatch = /^(#{1,6})\s+(.+)$/.exec(trimmed);
      if (headingMatch && headingMatch[1] && headingMatch[2]) {
        const h = createEmptyRichNode('heading');
        h.level = headingMatch[1].length;
        h.inlines = MarkdownParser.parseInline(headingMatch[2].trim(), defaultInlineStyle());
        blocks.push(h);
        i++;
        continue;
      }

      // Blockquote `> ...`
      if (trimmed.startsWith('>')) {
        const quoteLines: string[] = [];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          quoteLines.push(lines[i].trim().replace(/^>\s?/, ''));
          i++;
        }
        const q = createEmptyRichNode('quote');
        q.children = MarkdownParser.parse(quoteLines.join('\n'));
        blocks.push(q);
        continue;
      }

      // Unordered / ordered list
      if (/^[-*+]\s+/.test(trimmed) || /^\d+\.\s+/.test(trimmed)) {
        const ordered = /^\d+\.\s+/.test(trimmed);
        const list = createEmptyRichNode('list_block');
        list.ordered = ordered;
        while (i < lines.length) {
          const cur = lines[i].trim();
          const matched = ordered ? /^\d+\.\s+(.*)$/.exec(cur) : /^[-*+]\s+(.*)$/.exec(cur);
          if (!matched) {
            break;
          }
          const itemP = createEmptyRichNode('paragraph');
          itemP.inlines = MarkdownParser.parseInline(matched[1] ?? '', defaultInlineStyle());
          list.listItems.push([itemP]);
          i++;
        }
        blocks.push(list);
        continue;
      }

      // Standalone image line `![alt](url)`
      const imgMatch = /^!\[([^\]]*)\]\(([^)\s]+)\)$/.exec(trimmed);
      if (imgMatch && imgMatch[2]) {
        const url = NodeSeekSite.absoluteUrl(imgMatch[2]);
        if (NodeSeekSite.isStickerUrl(url)) {
          const p = createEmptyRichNode('paragraph');
          p.inlines = [createStickerInline(url, imgMatch[1] ?? '')];
          blocks.push(p);
        } else {
          const img = createEmptyRichNode('block_image');
          img.url = url;
          img.alt = imgMatch[1] ?? '';
          blocks.push(img);
        }
        i++;
        continue;
      }

      // Paragraph (accumulate lines until blank line or block starter)
      const paraLines: string[] = [];
      while (i < lines.length) {
        const t = lines[i].trim();
        if (
          t.length === 0 ||
          t.startsWith('```') ||
          t.startsWith('>') ||
          /^#{1,6}\s+/.test(t) ||
          /^([-*_])\1{2,}$/.test(t) ||
          /^[-*+]\s+/.test(t) ||
          /^\d+\.\s+/.test(t) ||
          /^!\[([^\]]*)\]\(([^)\s]+)\)$/.test(t)
        ) {
          break;
        }
        paraLines.push(lines[i]);
        i++;
      }

      if (paraLines.length > 0) {
        const inlines: InlineNode[] = [];
        for (let pIdx = 0; pIdx < paraLines.length; pIdx++) {
          if (pIdx > 0) {
            inlines.push(createLineBreakInline());
          }
          const lineInlines = MarkdownParser.parseInline(paraLines[pIdx], defaultInlineStyle());
          for (let k = 0; k < lineInlines.length; k++) {
            inlines.push(lineInlines[k]);
          }
        }
        const p = createEmptyRichNode('paragraph');
        p.inlines = inlines;
        blocks.push(p);
      }
    }

    return blocks;
  }

  static parseInline(text: string, style: InlineStyle): InlineNode[] {
    const out: InlineNode[] = [];
    let i = 0;
    let buf = '';

    const flush = (): void => {
      if (buf.length > 0) {
        out.push(createTextInline(buf, style));
        buf = '';
      }
    };

    while (i < text.length) {
      // Inline code `` `...` ``
      if (text.charAt(i) === '`') {
        const end = text.indexOf('`', i + 1);
        if (end > i + 1) {
          flush();
          out.push(createTextInline(text.slice(i + 1, end), cloneInlineStyle(style, undefined, undefined, undefined, true)));
          i = end + 1;
          continue;
        }
      }

      // Bold `**...**`
      if (text.startsWith('**', i)) {
        const end = text.indexOf('**', i + 2);
        if (end > i + 2) {
          flush();
          const inner = MarkdownParser.parseInline(
            text.slice(i + 2, end),
            cloneInlineStyle(style, true, undefined, undefined, undefined)
          );
          for (let k = 0; k < inner.length; k++) {
            out.push(inner[k]);
          }
          i = end + 2;
          continue;
        }
      }

      // Strikethrough `~~...~~`
      if (text.startsWith('~~', i)) {
        const end = text.indexOf('~~', i + 2);
        if (end > i + 2) {
          flush();
          const inner = MarkdownParser.parseInline(
            text.slice(i + 2, end),
            cloneInlineStyle(style, undefined, undefined, true, undefined)
          );
          for (let k = 0; k < inner.length; k++) {
            out.push(inner[k]);
          }
          i = end + 2;
          continue;
        }
      }

      // Inline image or sticker `![alt](url)`
      if (text.charAt(i) === '!' && i + 1 < text.length && text.charAt(i + 1) === '[') {
        const closeBracket = text.indexOf(']', i + 2);
        if (closeBracket > 0 && closeBracket + 1 < text.length && text.charAt(closeBracket + 1) === '(') {
          const closeParen = text.indexOf(')', closeBracket + 2);
          if (closeParen > closeBracket + 2) {
            flush();
            const alt = text.slice(i + 2, closeBracket);
            const url = NodeSeekSite.absoluteUrl(text.slice(closeBracket + 2, closeParen));
            out.push(createStickerInline(url, alt));
            i = closeParen + 1;
            continue;
          }
        }
      }

      // Link `[label](url)`
      if (text.charAt(i) === '[') {
        const closeBracket = text.indexOf(']', i + 1);
        if (closeBracket > i + 1 && closeBracket + 1 < text.length && text.charAt(closeBracket + 1) === '(') {
          const closeParen = text.indexOf(')', closeBracket + 2);
          if (closeParen > closeBracket + 2) {
            flush();
            const label = text.slice(i + 1, closeBracket);
            const url = NodeSeekSite.absoluteUrl(text.slice(closeBracket + 2, closeParen));
            out.push(createLinkInline(label, url, style));
            i = closeParen + 1;
            continue;
          }
        }
      }

      // Sticker shortcode `:ac01:` / `:yct001:` / `:xhj001:`
      if (text.charAt(i) === ':') {
        const m = /^:(ac|yct|xhj)(\d{2,3}):/.exec(text.slice(i));
        if (m && m[1] && m[2]) {
          flush();
          const url = NodeSeekSite.stickerUrl(m[1], m[2], 'png');
          out.push(createStickerInline(url, m[0]));
          i += m[0].length;
          continue;
        }
      }

      buf += text.charAt(i);
      i++;
    }
    flush();
    return out;
  }

  /**
   * Flattens Markdown to single-line preview for DM conversation snippets.
   */
  static flattenPreview(markdown: string): string {
    return markdown
      .replace(/!\[[^\]]*\]\([^)]*\/static\/image\/sticker\/[^)]*\)/g, '[表情]')
      .replace(/!\[[^\]]*\]\([^)]+\)/g, '[图片]')
      .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
      .replace(/```[\s\S]*?```/g, '[代码]')
      .replace(/`([^`]+)`/g, '$1')
      .replace(/[#>*_~]/g, '')
      .replace(/\s+/g, ' ')
      .trim();
  }
}
