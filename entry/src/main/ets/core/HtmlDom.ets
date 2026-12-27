const VOID_TAGS: string[] = [
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input',
  'link', 'meta', 'param', 'source', 'track', 'wbr'
];

const RAW_TEXT_TAGS: string[] = ['script', 'style', 'noscript'];

export class HtmlNode {
  readonly isText: boolean;
  readonly tag: string;
  text: string;
  readonly attrs: Map<string, string>;
  readonly classList: string[];
  readonly children: HtmlNode[];
  parent: HtmlNode | null;

  constructor(isText: boolean, tag: string, text: string = '') {
    this.isText = isText;
    this.tag = tag;
    this.text = text;
    this.attrs = new Map<string, string>();
    this.classList = [];
    this.children = [];
    this.parent = null;
  }

  hasAttr(name: string): boolean {
    return this.attrs.has(name.toLowerCase());
  }

  attr(name: string): string {
    return this.attrs.get(name.toLowerCase()) ?? '';
  }

  hasClass(cls: string): boolean {
    return this.classList.indexOf(cls) >= 0;
  }

  elementChildren(): HtmlNode[] {
    const out: HtmlNode[] = [];
    for (let i = 0; i < this.children.length; i++) {
      if (!this.children[i].isText) {
        out.push(this.children[i]);
      }
    }
    return out;
  }

  ownText(): string {
    let acc = '';
    for (let i = 0; i < this.children.length; i++) {
      if (this.children[i].isText) {
        acc += this.children[i].text;
      }
    }
    return acc.replace(/\s+/g, ' ').trim();
  }

  getText(): string {
    if (this.isText) {
      return this.text;
    }
    const parts: string[] = [];
    this.collectText(parts, false);
    return parts.join('').replace(/\s+/g, ' ').trim();
  }

  wholeText(): string {
    if (this.isText) {
      return this.text;
    }
    const parts: string[] = [];
    this.collectText(parts, true);
    return parts.join('');
  }

  private collectText(out: string[], preserveWhitespace: boolean): void {
    if (this.isText) {
      out.push(this.text);
      return;
    }
    if (this.tag === 'br') {
      out.push('\n');
      return;
    }
    for (let i = 0; i < this.children.length; i++) {
      this.children[i].collectText(out, preserveWhitespace);
    }
  }
}

export class HtmlDom {
  static decodeEntities(input: string): string {
    if (input.indexOf('&') < 0) {
      return input;
    }
    return input.replace(/&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);/g, (_match: string, entity: string): string => {
      if (entity.startsWith('#x') || entity.startsWith('#X')) {
        const cp = parseInt(entity.slice(2), 16);
        return isNaN(cp) ? _match : HtmlDom.safeFromCodePoint(cp);
      }
      if (entity.startsWith('#')) {
        const cp = parseInt(entity.slice(1), 10);
        return isNaN(cp) ? _match : HtmlDom.safeFromCodePoint(cp);
      }
      switch (entity) {
        case 'amp':
          return '&';
        case 'lt':
          return '<';
        case 'gt':
          return '>';
        case 'quot':
          return '"';
        case 'apos':
          return '\'';
        case 'nbsp':
          return ' ';
        case 'mdash':
          return '—';
        case 'ndash':
          return '–';
        case 'hellip':
          return '…';
        case 'copy':
          return '©';
        case 'middot':
          return '·';
        case 'laquo':
          return '«';
        case 'raquo':
          return '»';
        default:
          return _match;
      }
    });
  }

  private static safeFromCodePoint(cp: number): string {
    if (cp <= 0 || cp > 0x10FFFF) {
      return '';
    }
    try {
      return String.fromCodePoint(cp);
    } catch (_e) {
      return '';
    }
  }

  /**
   * Decodes Cloudflare XOR-hex email obfuscation (`data-cfemail` / `/cdn-cgi/l/email-protection#...`).
   */
  static decodeCfEmail(hex: string): string {
    const clean = hex.trim();
    if (clean.length < 4 || clean.length % 2 !== 0) {
      return '';
    }
    const key = parseInt(clean.slice(0, 2), 16);
    if (isNaN(key)) {
      return '';
    }
    let out = '';
    for (let i = 2; i < clean.length; i += 2) {
      const byteVal = parseInt(clean.slice(i, i + 2), 16);
      if (isNaN(byteVal)) {
        return '';
      }
      out += String.fromCharCode(byteVal ^ key);
    }
    return out;
  }

  /**
   * Slices NodeSeek HTML down to `#nsk-body-left`..`#nsk-right-panel-container` when present,
   * avoiding parsing navigation/sidebar boilerplate.
   */
  static parseMainBody(html: string): HtmlNode {
    let slice = html;
    const bodyLeftIdx = html.indexOf('id="nsk-body-left"');
    if (bodyLeftIdx >= 0) {
      const tagStart = html.lastIndexOf('<', bodyLeftIdx);
      const rightPanelIdx = html.indexOf('id="nsk-right-panel-container"', bodyLeftIdx);
      if (tagStart >= 0) {
        if (rightPanelIdx > tagStart) {
          const endTagStart = html.lastIndexOf('<', rightPanelIdx);
          if (endTagStart > tagStart) {
            slice = html.slice(tagStart, endTagStart);
          } else {
            slice = html.slice(tagStart);
          }
        } else {
          slice = html.slice(tagStart);
        }
      }
    }
    const root = HtmlDom.parseFragment(slice);
    HtmlDom.repairCfEmails(root);
    return root;
  }

  static parseFragment(html: string): HtmlNode {
    const root = new HtmlNode(false, '#root');
    const stack: HtmlNode[] = [root];
    const len = html.length;
    let i = 0;

    while (i < len) {
      const lt = html.indexOf('<', i);
      if (lt < 0) {
        const tail = html.slice(i);
        if (tail.length > 0) {
          HtmlDom.appendText(stack[stack.length - 1], HtmlDom.decodeEntities(tail));
        }
        break;
      }
      if (lt > i) {
        const textChunk = html.slice(i, lt);
        HtmlDom.appendText(stack[stack.length - 1], HtmlDom.decodeEntities(textChunk));
      }

      // Comment `<!-- ... -->`
      if (html.startsWith('<!--', lt)) {
        const commentEnd = html.indexOf('-->', lt + 4);
        i = commentEnd >= 0 ? commentEnd + 3 : len;
        continue;
      }
      // Doctype or processing instruction `<!...>` / `<?...>`
      if (lt + 1 < len && (html.charAt(lt + 1) === '!' || html.charAt(lt + 1) === '?')) {
        const gt = html.indexOf('>', lt + 2);
        i = gt >= 0 ? gt + 1 : len;
        continue;
      }
      // Closing tag `</tag>`
      if (lt + 1 < len && html.charAt(lt + 1) === '/') {
        const gt = html.indexOf('>', lt + 2);
        if (gt < 0) {
          break;
        }
        const closeName = html.slice(lt + 2, gt).trim().toLowerCase();
        // Pop back to matching open tag if found in stack (protecting against mismatched tags)
        for (let s = stack.length - 1; s >= 1; s--) {
          if (stack[s].tag === closeName) {
            stack.length = s;
            break;
          }
        }
        i = gt + 1;
        continue;
      }

      // Opening tag `<tag ...>`
      let cursor = lt + 1;
      while (cursor < len && HtmlDom.isTagNameChar(html.charAt(cursor))) {
        cursor++;
      }
      if (cursor === lt + 1) {
        // Lone `<` in prose
        HtmlDom.appendText(stack[stack.length - 1], '<');
        i = lt + 1;
        continue;
      }

      const tagName = html.slice(lt + 1, cursor).toLowerCase();
      const node = new HtmlNode(false, tagName);
      let selfClosing = false;

      // Parse attributes until `>`
      while (cursor < len) {
        while (cursor < len && HtmlDom.isSpace(html.charAt(cursor))) {
          cursor++;
        }
        if (cursor >= len) {
          break;
        }
        if (html.charAt(cursor) === '>') {
          cursor++;
          break;
        }
        if (html.charAt(cursor) === '/' && cursor + 1 < len && html.charAt(cursor + 1) === '>') {
          selfClosing = true;
          cursor += 2;
          break;
        }

        // Attribute name
        const attrStart = cursor;
        while (
          cursor < len &&
          !HtmlDom.isSpace(html.charAt(cursor)) &&
          html.charAt(cursor) !== '=' &&
          html.charAt(cursor) !== '>' &&
          html.charAt(cursor) !== '/'
        ) {
          cursor++;
        }
        const attrName = html.slice(attrStart, cursor).toLowerCase();
        if (attrName.length === 0) {
          cursor++;
          continue;
        }

        while (cursor < len && HtmlDom.isSpace(html.charAt(cursor))) {
          cursor++;
        }
        let attrVal = '';
        if (cursor < len && html.charAt(cursor) === '=') {
          cursor++;
          while (cursor < len && HtmlDom.isSpace(html.charAt(cursor))) {
            cursor++;
          }
          if (cursor < len && (html.charAt(cursor) === '"' || html.charAt(cursor) === '\'')) {
            const quote = html.charAt(cursor);
            cursor++;
            const valStart = cursor;
            while (cursor < len && html.charAt(cursor) !== quote) {
              cursor++;
            }
            attrVal = HtmlDom.decodeEntities(html.slice(valStart, cursor));
            if (cursor < len && html.charAt(cursor) === quote) {
              cursor++;
            }
          } else {
            const valStart = cursor;
            while (cursor < len && !HtmlDom.isSpace(html.charAt(cursor)) && html.charAt(cursor) !== '>') {
              cursor++;
            }
            attrVal = HtmlDom.decodeEntities(html.slice(valStart, cursor));
          }
        }
        node.attrs.set(attrName, attrVal);
        if (attrName === 'class' && attrVal.length > 0) {
          const classes = attrVal.trim().split(/\s+/);
          for (let c = 0; c < classes.length; c++) {
            if (classes[c].length > 0) {
              node.classList.push(classes[c]);
            }
          }
        }
      }

      const parent = stack[stack.length - 1];
      node.parent = parent;
      parent.children.push(node);

      // Skip raw text tags (`<script>`, `<style>`, `<noscript>`)
      if (RAW_TEXT_TAGS.indexOf(tagName) >= 0 && !selfClosing) {
        const closePattern = `</${tagName}`;
        const lowerSlice = html.toLowerCase();
        const closePos = lowerSlice.indexOf(closePattern, cursor);
        if (closePos >= 0) {
          const closeGt = html.indexOf('>', closePos + closePattern.length);
          i = closeGt >= 0 ? closeGt + 1 : len;
        } else {
          i = len;
        }
        // Remove script/style node from tree to keep DOM clean
        parent.children.pop();
        continue;
      }

      if (!selfClosing && VOID_TAGS.indexOf(tagName) < 0) {
        stack.push(node);
      }
      i = cursor;
    }

    return root;
  }

  private static appendText(parent: HtmlNode, text: string): void {
    if (text.length === 0) {
      return;
    }
    const textNode = new HtmlNode(true, '#text', text);
    textNode.parent = parent;
    parent.children.push(textNode);
  }

  private static isTagNameChar(ch: string): boolean {
    const c = ch.charCodeAt(0);
    return (
      (c >= 65 && c <= 90) ||
      (c >= 97 && c <= 122) ||
      (c >= 48 && c <= 57) ||
      ch === '-' ||
      ch === '_' ||
      ch === ':'
    );
  }

  private static isSpace(ch: string): boolean {
    return ch === ' ' || ch === '\n' || ch === '\r' || ch === '\t' || ch === '\f';
  }

  private static repairCfEmails(node: HtmlNode): void {
    if (node.isText) {
      return;
    }
    if (node.tag === 'a') {
      const href = node.attr('href');
      const idx = href.indexOf('/cdn-cgi/l/email-protection#');
      if (idx >= 0) {
        const decoded = HtmlDom.decodeCfEmail(href.slice(idx + '/cdn-cgi/l/email-protection#'.length));
        if (decoded.length > 0) {
          node.attrs.set('href', `mailto:${decoded}`);
          node.children.length = 0;
          HtmlDom.appendText(node, decoded);
          return;
        }
      }
    }
    if (node.hasAttr('data-cfemail')) {
      const decoded = HtmlDom.decodeCfEmail(node.attr('data-cfemail'));
      if (decoded.length > 0) {
        node.children.length = 0;
        HtmlDom.appendText(node, decoded);
        return;
      }
    }
    for (let i = 0; i < node.children.length; i++) {
      HtmlDom.repairCfEmails(node.children[i]);
    }
  }
}
