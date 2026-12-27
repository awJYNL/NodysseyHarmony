export interface InlineStyle {
  bold: boolean;
  italic: boolean;
  strikethrough: boolean;
  code: boolean;
}

export type InlineNodeKind = 'text' | 'link' | 'sticker' | 'image' | 'quote_ref' | 'line_break';

export interface InlineNode {
  kind: InlineNodeKind;
  text: string;
  url: string;
  alt: string;
  name: string;
  floor: string;
  style: InlineStyle;
}

export type RichNodeKind =
  | 'paragraph'
  | 'heading'
  | 'block_image'
  | 'code_block'
  | 'quote'
  | 'list_block'
  | 'table'
  | 'fold'
  | 'tabs'
  | 'divider'
  | 'vote_placeholder'
  | 'stardust_receive';

export interface MagicTabItem {
  title: string;
  children: RichNode[];
}

export interface RichNode {
  kind: RichNodeKind;
  inlines: InlineNode[];
  level: number;
  url: string;
  alt: string;
  code: string;
  language: string;
  children: RichNode[];
  ordered: boolean;
  listItems: RichNode[][];
  tableRows: InlineNode[][][];
  title: string;
  open: boolean;
  tabs: MagicTabItem[];
  voteId: number;
  stardustMemberId: number;
  stardustAmount: number;
  stardustRefId: number;
}

export function defaultInlineStyle(): InlineStyle {
  return {
    bold: false,
    italic: false,
    strikethrough: false,
    code: false
  };
}

export function cloneInlineStyle(
  src: InlineStyle,
  bold?: boolean,
  italic?: boolean,
  strikethrough?: boolean,
  code?: boolean
): InlineStyle {
  return {
    bold: bold !== undefined ? bold : src.bold,
    italic: italic !== undefined ? italic : src.italic,
    strikethrough: strikethrough !== undefined ? strikethrough : src.strikethrough,
    code: code !== undefined ? code : src.code
  };
}

export function createTextInline(text: string, style?: InlineStyle): InlineNode {
  return {
    kind: 'text',
    text: text,
    url: '',
    alt: '',
    name: '',
    floor: '',
    style: style ? style : defaultInlineStyle()
  };
}

export function createLinkInline(text: string, url: string, style?: InlineStyle): InlineNode {
  return {
    kind: 'link',
    text: text,
    url: url,
    alt: '',
    name: '',
    floor: '',
    style: style ? style : defaultInlineStyle()
  };
}

export function createStickerInline(url: string, alt: string): InlineNode {
  return {
    kind: 'sticker',
    text: alt.length > 0 ? alt : '[表情]',
    url: url,
    alt: alt,
    name: '',
    floor: '',
    style: defaultInlineStyle()
  };
}

export function createInlineImage(url: string, alt: string): InlineNode {
  return {
    kind: 'image',
    text: alt.length > 0 ? alt : '[图片]',
    url: url,
    alt: alt,
    name: '',
    floor: '',
    style: defaultInlineStyle()
  };
}

export function createQuoteRefInline(name: string, floor: string, url: string): InlineNode {
  return {
    kind: 'quote_ref',
    text: `@${name} ${floor}`,
    url: url,
    alt: '',
    name: name,
    floor: floor,
    style: defaultInlineStyle()
  };
}

export function createLineBreakInline(): InlineNode {
  return {
    kind: 'line_break',
    text: '\n',
    url: '',
    alt: '',
    name: '',
    floor: '',
    style: defaultInlineStyle()
  };
}

export function createEmptyRichNode(kind: RichNodeKind): RichNode {
  return {
    kind: kind,
    inlines: [],
    level: 0,
    url: '',
    alt: '',
    code: '',
    language: '',
    children: [],
    ordered: false,
    listItems: [],
    tableRows: [],
    title: '',
    open: false,
    tabs: [],
    voteId: 0,
    stardustMemberId: 0,
    stardustAmount: 0,
    stardustRefId: 0
  };
}

export function extractAllImageUrls(nodes: RichNode[]): string[] {
  const urls: string[] = [];
  const walk = (list: RichNode[]): void => {
    for (let i = 0; i < list.length; i++) {
      const n = list[i];
      if (n.kind === 'block_image' && n.url.length > 0) {
        if (urls.indexOf(n.url) < 0) {
          urls.push(n.url);
        }
      }
      if (n.inlines.length > 0) {
        for (let j = 0; j < n.inlines.length; j++) {
          const inl = n.inlines[j];
          if (inl.kind === 'image' && inl.url.length > 0 && urls.indexOf(inl.url) < 0) {
            urls.push(inl.url);
          }
        }
      }
      if (n.children.length > 0) {
        walk(n.children);
      }
      if (n.listItems.length > 0) {
        for (let k = 0; k < n.listItems.length; k++) {
          walk(n.listItems[k]);
        }
      }
      if (n.tabs.length > 0) {
        for (let t = 0; t < n.tabs.length; t++) {
          walk(n.tabs[t].children);
        }
      }
      if (n.tableRows.length > 0) {
        for (let r = 0; r < n.tableRows.length; r++) {
          const row = n.tableRows[r];
          for (let c = 0; c < row.length; c++) {
            const cell = row[c];
            for (let x = 0; x < cell.length; x++) {
              if (cell[x].kind === 'image' && cell[x].url.length > 0 && urls.indexOf(cell[x].url) < 0) {
                urls.push(cell[x].url);
              }
            }
          }
        }
      }
    }
  };
  walk(nodes);
  return urls;
}
