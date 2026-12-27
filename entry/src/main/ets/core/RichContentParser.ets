import { HtmlNode } from './HtmlDom';
import { NodeSeekSite } from '../model/SiteConfig';
import {
  cloneInlineStyle,
  createEmptyRichNode,
  createInlineImage,
  createLineBreakInline,
  createLinkInline,
  createQuoteRefInline,
  createStickerInline,
  createTextInline,
  defaultInlineStyle,
  InlineNode,
  InlineStyle,
  MagicTabItem,
  RichNode
} from '../model/RichNode';

/**
 * Converts NodeSeek HTML inside `article.post-content` / `div.signature` into native RichNode AST.
 */
export class RichContentParser {
  static parse(article: HtmlNode | null): RichNode[] {
    if (!article) {
      return [];
    }
    return RichContentParser.parseBlocks(article.children);
  }

  private static parseBlocks(nodes: HtmlNode[]): RichNode[] {
    const blocks: RichNode[] = [];
    let looseInlines: InlineNode[] = [];

    const flushLoose = (): void => {
      if (looseInlines.length === 0) {
        return;
      }
      const trimmed = RichContentParser.finishInlines(looseInlines);
      if (trimmed.length > 0) {
        const p = createEmptyRichNode('paragraph');
        p.inlines = trimmed;
        blocks.push(p);
      }
      looseInlines = [];
    };

    for (let i = 0; i < nodes.length; i++) {
      const node = nodes[i];
      if (node.isText) {
        if (node.text.trim().length > 0) {
          looseInlines.push(createTextInline(node.text));
        }
      } else {
        const parsedBlocks = RichContentParser.parseBlockElement(node);
        if (parsedBlocks !== null) {
          flushLoose();
          for (let j = 0; j < parsedBlocks.length; j++) {
            blocks.push(parsedBlocks[j]);
          }
        } else {
          RichContentParser.parseInlineNode(node, defaultInlineStyle(), looseInlines);
        }
      }
    }
    flushLoose();
    return blocks;
  }

  private static parseBlockElement(el: HtmlNode): RichNode[] | null {
    switch (el.tag) {
      case 'p':
        return RichContentParser.inlineRuns(el, 'paragraph', 0);
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6': {
        const lv = parseInt(el.tag.slice(1), 10);
        return RichContentParser.inlineRuns(el, 'heading', isNaN(lv) ? 3 : lv);
      }
      case 'pre':
        return [RichContentParser.parseCodeBlock(el)];
      case 'blockquote': {
        const q = createEmptyRichNode('quote');
        q.children = RichContentParser.parseBlocks(el.children);
        return [q];
      }
      case 'ul':
        return [RichContentParser.parseListBlock(el, false)];
      case 'ol':
        return [RichContentParser.parseListBlock(el, true)];
      case 'hr':
        return [createEmptyRichNode('divider')];
      case 'table':
        return [RichContentParser.parseTable(el)];
      case 'details':
        return [RichContentParser.parseFold(el)];
      case 'div':
        if (el.hasClass('quote')) {
          const q = createEmptyRichNode('quote');
          q.children = RichContentParser.parseBlocks(el.children);
          return [q];
        }
        if (el.hasClass('nsk-magic-tabs')) {
          return RichContentParser.parseMagicTabs(el);
        }
        return RichContentParser.inlineRuns(el, 'paragraph', 0);
      case 'img':
        if (RichContentParser.isSticker(el)) {
          return null;
        }
        return [RichContentParser.createBlockImage(el)];
      case 'a': {
        const marker = RichContentParser.parseAppMarker(el);
        return marker ? [marker] : null;
      }
      default:
        return null;
    }
  }

  private static inlineRuns(el: HtmlNode, kind: 'paragraph' | 'heading', headingLevel: number): RichNode[] {
    const blocks: RichNode[] = [];
    let inlineNodes: HtmlNode[] = [];

    const flushInlines = (): void => {
      if (inlineNodes.length === 0) {
        return;
      }
      const inlines = RichContentParser.finishInlines(
        RichContentParser.parseInlines(inlineNodes, defaultInlineStyle())
      );
      if (inlines.length > 0) {
        const block = createEmptyRichNode(kind);
        block.level = headingLevel;
        block.inlines = inlines;
        blocks.push(block);
      }
      inlineNodes = [];
    };

    for (let i = 0; i < el.children.length; i++) {
      const child = el.children[i];
      const marker = RichContentParser.parseAppMarker(child);
      if (marker) {
        flushInlines();
        blocks.push(marker);
        continue;
      }
      const imgEl = RichContentParser.extractSingleBlockImage(child);
      if (imgEl) {
        flushInlines();
        blocks.push(RichContentParser.createBlockImage(imgEl));
        continue;
      }
      inlineNodes.push(child);
    }
    flushInlines();
    return blocks;
  }

  private static parseAppMarker(node: HtmlNode): RichNode | null {
    if (node.isText) {
      return null;
    }
    const anchor = node.tag === 'a' ? node : RichContentParser.findAppMarkerAnchor(node);
    if (!anchor) {
      return null;
    }
    const href = anchor.attr('data-href');
    if (!href.startsWith('nsapp://')) {
      return null;
    }
    const m = /^nsapp:\/\/([-a-z0-9]+)\?(\S+)$/.exec(href);
    if (!m || !m[1] || !m[2]) {
      return null;
    }
    const kind = m[1];
    const query = m[2];
    if (kind === 'vote') {
      const idMatch = /\bid=(\d+)/.exec(query);
      if (idMatch && idMatch[1]) {
        const n = createEmptyRichNode('vote_placeholder');
        n.voteId = parseInt(idMatch[1], 10);
        return n;
      }
    } else if (kind === 'stardust-receive') {
      const memMatch = /\bmember_id=(\d+)/.exec(query);
      const diffMatch = /\bdiff=(\d+)/.exec(query);
      const refMatch = /\bref_id=(\d+)/.exec(query);
      if (memMatch && memMatch[1]) {
        const n = createEmptyRichNode('stardust_receive');
        n.stardustMemberId = parseInt(memMatch[1], 10);
        n.stardustAmount = diffMatch && diffMatch[1] ? parseInt(diffMatch[1], 10) : 0;
        n.stardustRefId = refMatch && refMatch[1] ? parseInt(refMatch[1], 10) : 0;
        return n;
      }
    }
    return null;
  }

  private static findAppMarkerAnchor(root: HtmlNode): HtmlNode | null {
    for (let i = 0; i < root.children.length; i++) {
      const ch = root.children[i];
      if (!ch.isText) {
        if (ch.tag === 'a' && ch.attr('data-href').startsWith('nsapp://')) {
          return ch;
        }
        const nested = RichContentParser.findAppMarkerAnchor(ch);
        if (nested) {
          return nested;
        }
      }
    }
    return null;
  }

  private static extractSingleBlockImage(node: HtmlNode): HtmlNode | null {
    if (node.isText) {
      return null;
    }
    if (node.tag === 'img') {
      return RichContentParser.isSticker(node) ? null : node;
    }
    if (node.children.length === 0) {
      return null;
    }
    let foundImg: HtmlNode | null = null;
    let aborted = false;

    const walk = (el: HtmlNode): void => {
      for (let i = 0; i < el.children.length; i++) {
        if (aborted) {
          return;
        }
        const c = el.children[i];
        if (c.isText) {
          if (c.text.trim().length > 0) {
            aborted = true;
            return;
          }
        } else if (c.tag === 'img') {
          if (foundImg !== null) {
            aborted = true;
            return;
          }
          foundImg = c;
        } else {
          walk(c);
        }
      }
    };
    walk(node);
    if (aborted || !foundImg) {
      return null;
    }
    return RichContentParser.isSticker(foundImg) ? null : foundImg;
  }

  private static createBlockImage(imgEl: HtmlNode): RichNode {
    const n = createEmptyRichNode('block_image');
    n.url = NodeSeekSite.absoluteUrl(imgEl.attr('src'));
    n.alt = imgEl.attr('alt').trim();
    return n;
  }

  private static parseMagicTabs(el: HtmlNode): RichNode[] {
    const tabs: MagicTabItem[] = [];
    const orphans: HtmlNode[] = [];
    let currentTitle: string | null = null;
    let currentBody: HtmlNode[] = [];

    const flush = (): void => {
      if (currentTitle === null) {
        return;
      }
      tabs.push({
        title: currentTitle,
        children: RichContentParser.parseBlocks(currentBody)
      });
      currentTitle = null;
      currentBody = [];
    };

    const children = el.elementChildren();
    for (let i = 0; i < children.length; i++) {
      const ch = children[i];
      if (ch.hasClass('nsk-magic-tab-title')) {
        flush();
        currentTitle = ch.getText();
      } else if (ch.hasClass('nsk-magic-tab-body')) {
        for (let j = 0; j < ch.children.length; j++) {
          currentBody.push(ch.children[j]);
        }
      } else if (currentTitle === null) {
        orphans.push(ch);
      } else {
        currentBody.push(ch);
      }
    }
    flush();

    if (tabs.length === 0) {
      return RichContentParser.inlineRuns(el, 'paragraph', 0);
    }
    const result = RichContentParser.parseBlocks(orphans);
    const tabsNode = createEmptyRichNode('tabs');
    tabsNode.tabs = tabs;
    result.push(tabsNode);
    return result;
  }

  private static parseFold(el: HtmlNode): RichNode {
    let summary: HtmlNode | null = null;
    const bodyChildren: HtmlNode[] = [];
    for (let i = 0; i < el.children.length; i++) {
      const ch = el.children[i];
      if (!ch.isText && ch.tag === 'summary' && summary === null) {
        summary = ch;
      } else {
        bodyChildren.push(ch);
      }
    }
    const fold = createEmptyRichNode('fold');
    fold.title = summary ? summary.getText() : '展开详情';
    fold.children = RichContentParser.parseBlocks(bodyChildren);
    fold.open = el.hasAttr('open');
    return fold;
  }

  private static parseCodeBlock(el: HtmlNode): RichNode {
    const codeEl = RichContentParser.findFirstTag(el, 'code') ?? el;
    let language = '';
    for (let i = 0; i < codeEl.classList.length; i++) {
      if (codeEl.classList[i].startsWith('language-')) {
        language = codeEl.classList[i].slice('language-'.length);
        break;
      }
    }
    // Strip ANSI escape sequences cleanly while preserving readable terminal output
    const raw = RichContentParser.extractCodeText(codeEl);
    const cleaned = raw.replace(/\u001b\[[0-9;]*[A-Za-z]/g, '').replace(/\r\n/g, '\n');
    const block = createEmptyRichNode('code_block');
    block.code = cleaned;
    block.language = language;
    return block;
  }

  private static extractCodeText(node: HtmlNode): string {
    if (node.isText) {
      return node.text;
    }
    if (node.tag === 'br') {
      return '\n';
    }
    // NodeSeek emits `<span data-ansicode="27"></span>` before `[36m`
    if (node.hasAttr('data-ansicode') && node.attr('data-ansicode') === '27') {
      return '\u001b';
    }
    let acc = '';
    for (let i = 0; i < node.children.length; i++) {
      acc += RichContentParser.extractCodeText(node.children[i]);
    }
    return acc;
  }

  private static parseListBlock(el: HtmlNode, ordered: boolean): RichNode {
    const list = createEmptyRichNode('list_block');
    list.ordered = ordered;
    const elems = el.elementChildren();
    for (let i = 0; i < elems.length; i++) {
      if (elems[i].tag === 'li') {
        list.listItems.push(RichContentParser.parseBlocks(elems[i].children));
      }
    }
    return list;
  }

  private static parseTable(el: HtmlNode): RichNode {
    const table = createEmptyRichNode('table');
    const collectRows = (node: HtmlNode): void => {
      for (let i = 0; i < node.children.length; i++) {
        const ch = node.children[i];
        if (ch.isText) {
          continue;
        }
        if (ch.tag === 'tr') {
          const row: InlineNode[][] = [];
          for (let j = 0; j < ch.children.length; j++) {
            const cell = ch.children[j];
            if (!cell.isText && (cell.tag === 'th' || cell.tag === 'td')) {
              const cellInlines = RichContentParser.finishInlines(
                RichContentParser.parseInlines(cell.children, defaultInlineStyle())
              );
              row.push(cellInlines);
            }
          }
          if (row.length > 0) {
            table.tableRows.push(row);
          }
        } else {
          collectRows(ch);
        }
      }
    };
    collectRows(el);
    return table;
  }

  private static findFirstTag(root: HtmlNode, tagName: string): HtmlNode | null {
    for (let i = 0; i < root.children.length; i++) {
      const ch = root.children[i];
      if (!ch.isText) {
        if (ch.tag === tagName) {
          return ch;
        }
        const nested = RichContentParser.findFirstTag(ch, tagName);
        if (nested) {
          return nested;
        }
      }
    }
    return null;
  }

  private static parseInlines(nodes: HtmlNode[], style: InlineStyle): InlineNode[] {
    const out: InlineNode[] = [];
    for (let i = 0; i < nodes.length; i++) {
      RichContentParser.parseInlineNode(nodes[i], style, out);
    }
    return out;
  }

  private static parseInlineNode(node: HtmlNode, style: InlineStyle, out: InlineNode[]): void {
    if (node.isText) {
      if (node.text.length > 0) {
        out.push(createTextInline(node.text, style));
      }
      return;
    }
    switch (node.tag) {
      case 'br':
        out.push(createLineBreakInline());
        return;
      case 'strong':
      case 'b': {
        const next = cloneInlineStyle(style, true, undefined, undefined, undefined);
        for (let i = 0; i < node.children.length; i++) {
          RichContentParser.parseInlineNode(node.children[i], next, out);
        }
        return;
      }
      case 'em':
      case 'i': {
        const next = cloneInlineStyle(style, undefined, true, undefined, undefined);
        for (let i = 0; i < node.children.length; i++) {
          RichContentParser.parseInlineNode(node.children[i], next, out);
        }
        return;
      }
      case 'del':
      case 's':
      case 'strike': {
        const next = cloneInlineStyle(style, undefined, undefined, true, undefined);
        for (let i = 0; i < node.children.length; i++) {
          RichContentParser.parseInlineNode(node.children[i], next, out);
        }
        return;
      }
      case 'code': {
        const next = cloneInlineStyle(style, undefined, undefined, undefined, true);
        out.push(createTextInline(node.wholeText(), next));
        return;
      }
      case 'a': {
        if (RichContentParser.parseAppMarker(node) !== null) {
          return;
        }
        const url = NodeSeekSite.absoluteUrl(node.attr('href'));
        const txt = node.getText();
        if (txt.length === 0) {
          for (let i = 0; i < node.children.length; i++) {
            RichContentParser.parseInlineNode(node.children[i], style, out);
          }
          return;
        }
        if (url.length === 0) {
          out.push(createTextInline(txt, style));
        } else {
          out.push(createLinkInline(txt, url, style));
        }
        return;
      }
      case 'img': {
        const url = NodeSeekSite.absoluteUrl(node.attr('src'));
        if (url.length > 0) {
          const alt = node.attr('alt').trim();
          if (RichContentParser.isSticker(node)) {
            out.push(createStickerInline(url, alt));
          } else {
            out.push(createInlineImage(url, alt));
          }
        }
        return;
      }
      default:
        for (let i = 0; i < node.children.length; i++) {
          RichContentParser.parseInlineNode(node.children[i], style, out);
        }
    }
  }

  private static isSticker(el: HtmlNode): boolean {
    return el.hasClass('sticker') || NodeSeekSite.isStickerUrl(el.attr('src'));
  }

  static finishInlines(inlines: InlineNode[]): InlineNode[] {
    const trimmed = RichContentParser.trimInlines(inlines);
    const cleaned = RichContentParser.dropSpaceAfterBreaks(trimmed);
    return RichContentParser.foldQuoteRefs(cleaned);
  }

  private static trimInlines(inlines: InlineNode[]): InlineNode[] {
    let start = 0;
    let end = inlines.length;
    while (start < end && RichContentParser.isBlankInline(inlines[start])) {
      start++;
    }
    while (end > start && RichContentParser.isBlankInline(inlines[end - 1])) {
      end--;
    }
    if (start >= end) {
      return [];
    }
    return inlines.slice(start, end);
  }

  private static isBlankInline(n: InlineNode): boolean {
    return (n.kind === 'text' && n.text.trim().length === 0) || n.kind === 'line_break';
  }

  private static dropSpaceAfterBreaks(inlines: InlineNode[]): InlineNode[] {
    const out: InlineNode[] = [];
    let atLineStart = false;
    for (let i = 0; i < inlines.length; i++) {
      const n = inlines[i];
      if (n.kind === 'line_break') {
        atLineStart = true;
        out.push(n);
      } else if (!atLineStart) {
        out.push(n);
      } else if (n.kind === 'text') {
        const trimmed = n.text.replace(/^\s+/, '');
        if (trimmed.length === 0) {
          continue;
        }
        atLineStart = false;
        out.push(createTextInline(trimmed, n.style));
      } else {
        atLineStart = false;
        out.push(n);
      }
    }
    return out;
  }

  private static foldQuoteRefs(inlines: InlineNode[]): InlineNode[] {
    if (inlines.length < 2) {
      return inlines;
    }
    const out: InlineNode[] = [];
    let i = 0;
    while (i < inlines.length) {
      const cur = inlines[i];
      if (cur.kind === 'link' && cur.text.startsWith('@')) {
        let nextIdx = i + 1;
        if (nextIdx < inlines.length && inlines[nextIdx].kind === 'text' && inlines[nextIdx].text.trim().length === 0) {
          nextIdx++;
        }
        if (nextIdx < inlines.length && inlines[nextIdx].kind === 'link') {
          const floorText = inlines[nextIdx].text.trim();
          if (/^#\d+$/.test(floorText)) {
            out.push(createQuoteRefInline(cur.text.slice(1), floorText, inlines[nextIdx].url));
            i = nextIdx + 1;
            continue;
          }
        }
      }
      out.push(cur);
      i++;
    }
    return out;
  }
}
