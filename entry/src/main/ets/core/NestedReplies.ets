import { PostContent } from '../model/ForumModels';
import { InlineNode, RichNode } from '../model/RichNode';
import { NodeSeekSite } from '../model/SiteConfig';

export interface NestedReplyGraph {
  byFloor: Map<number, PostContent>;
  parentFloorByFloor: Map<number, number>;
  allTargetsByFloor: Map<number, number[]>;
  childrenByFloor: Map<number, PostContent[]>;
  descendantsByRoot: Map<number, PostContent[]>;
  rootOfFloor: Map<number, number>;
}

export interface TreeCommentRow {
  comment: PostContent;
  depth: number;
  parentFloor: number;
  parentAuthor: string;
  otherTargets: number[];
  hasChildren: boolean;
  isCollapsed: boolean;
  hiddenCount: number;
  isCrossPage: boolean;
  pageNumber: number;
  rootFloor: number;
  cleanSnippet: string;
}

/**
 * Builds NodeSeek floor-to-floor reply relationships (`@user #N`, quote refs, post-anchor links)
 * powering the 4 comment layout modes: 关闭 / 归组 / 树状 / 内嵌.
 */
export class NestedReplies {
  static buildGraph(comments: PostContent[]): NestedReplyGraph {
    const byFloor = new Map<number, PostContent>();
    for (let i = 0; i < comments.length; i++) {
      const c = comments[i];
      if (c.floorNumber > 0) {
        byFloor.set(c.floorNumber, c);
      }
    }

    const parentFloorByFloor = new Map<number, number>();
    const allTargetsByFloor = new Map<number, number[]>();
    const childrenByFloor = new Map<number, PostContent[]>();

    for (let i = 0; i < comments.length; i++) {
      const c = comments[i];
      if (c.floorNumber <= 0) {
        continue;
      }
      const targets = NestedReplies.extractTargetFloors(c);
      if (targets.length > 0) {
        allTargetsByFloor.set(c.floorNumber, targets);
      }
      // Primary parent = first referenced floor strictly earlier than this floor that exists in loaded list
      let primaryParent = 0;
      for (let t = 0; t < targets.length; t++) {
        const cand = targets[t];
        if (cand > 0 && cand < c.floorNumber && byFloor.has(cand)) {
          primaryParent = cand;
          break;
        }
      }
      if (primaryParent > 0) {
        parentFloorByFloor.set(c.floorNumber, primaryParent);
        const list = childrenByFloor.get(primaryParent) ?? [];
        list.push(c);
        childrenByFloor.set(primaryParent, list);
      }
    }

    // Sort children lists by floorNumber ascending
    childrenByFloor.forEach((list: PostContent[]) => {
      list.sort((a: PostContent, b: PostContent) => a.floorNumber - b.floorNumber);
    });

    // Resolve root floor and aggregate all descendants per root
    const rootOfFloor = new Map<number, number>();
    const descendantsByRoot = new Map<number, PostContent[]>();

    for (let i = 0; i < comments.length; i++) {
      const c = comments[i];
      if (c.floorNumber <= 0) {
        continue;
      }
      let cur = c.floorNumber;
      let hops = 0;
      while (parentFloorByFloor.has(cur) && hops < 32) {
        cur = parentFloorByFloor.get(cur) ?? cur;
        hops += 1;
      }
      rootOfFloor.set(c.floorNumber, cur);
      if (cur !== c.floorNumber) {
        const desc = descendantsByRoot.get(cur) ?? [];
        desc.push(c);
        descendantsByRoot.set(cur, desc);
      }
    }

    descendantsByRoot.forEach((list: PostContent[]) => {
      list.sort((a: PostContent, b: PostContent) => a.floorNumber - b.floorNumber);
    });

    return {
      byFloor: byFloor,
      parentFloorByFloor: parentFloorByFloor,
      allTargetsByFloor: allTargetsByFloor,
      childrenByFloor: childrenByFloor,
      descendantsByRoot: descendantsByRoot,
      rootOfFloor: rootOfFloor
    };
  }

  /**
   * Builds DFS-ordered flattened rows for `树状` (Tree) view with per-branch collapse support.
   */
  static buildTreeRows(
    comments: PostContent[],
    graph: NestedReplyGraph,
    collapsedFloors: Set<number>
  ): TreeCommentRow[] {
    const out: TreeCommentRow[] = [];
    const visited = new Set<number>();

    const countSubtree = (floorNum: number): number => {
      const kids = graph.childrenByFloor.get(floorNum);
      if (!kids || kids.length === 0) {
        return 0;
      }
      let sum = 0;
      for (let i = 0; i < kids.length; i++) {
        sum += 1 + countSubtree(kids[i].floorNumber);
      }
      return sum;
    };

    const visit = (cmt: PostContent, depth: number, parentFloor: number, rootFloor: number): void => {
      if (cmt.floorNumber > 0 && visited.has(cmt.floorNumber)) {
        return;
      }
      if (cmt.floorNumber > 0) {
        visited.add(cmt.floorNumber);
      }
      const kids = cmt.floorNumber > 0 ? (graph.childrenByFloor.get(cmt.floorNumber) ?? []) : [];
      const hasChildren = kids.length > 0;
      const isCollapsed = hasChildren && collapsedFloors.has(cmt.floorNumber);
      const hiddenCount = isCollapsed ? countSubtree(cmt.floorNumber) : 0;
      const parentPost = parentFloor > 0 ? (graph.byFloor.get(parentFloor) ?? null) : null;
      const allTargets = graph.allTargetsByFloor.get(cmt.floorNumber) ?? [];
      const otherTargets: number[] = [];
      for (let i = 0; i < allTargets.length; i++) {
        if (allTargets[i] !== parentFloor && allTargets[i] >= 0) {
          otherTargets.push(allTargets[i]);
        }
      }
      const cmtPage = cmt.floorNumber > 0 ? NodeSeekSite.pageOfFloor(cmt.floorNumber) : 1;
      const parentPage = parentFloor > 0 ? NodeSeekSite.pageOfFloor(parentFloor) : cmtPage;

      out.push({
        comment: cmt,
        depth: depth,
        parentFloor: parentFloor,
        parentAuthor: parentPost ? parentPost.authorName : '',
        otherTargets: otherTargets,
        hasChildren: hasChildren,
        isCollapsed: isCollapsed,
        hiddenCount: hiddenCount,
        isCrossPage: parentFloor > 0 && cmtPage !== parentPage,
        pageNumber: cmtPage,
        rootFloor: rootFloor,
        cleanSnippet: NestedReplies.cleanPreviewText(cmt, 140)
      });

      if (!isCollapsed) {
        for (let i = 0; i < kids.length; i++) {
          visit(kids[i], Math.min(depth + 1, 3), cmt.floorNumber, rootFloor);
        }
      }
    };

    for (let i = 0; i < comments.length; i++) {
      const c = comments[i];
      if (c.floorNumber > 0 && graph.parentFloorByFloor.has(c.floorNumber)) {
        continue;
      }
      visit(c, 0, 0, c.floorNumber);
    }

    // Safety pass for any unvisited items (e.g., floorNumber <= 0)
    for (let i = 0; i < comments.length; i++) {
      const c = comments[i];
      if (c.floorNumber <= 0 || !visited.has(c.floorNumber)) {
        visit(c, 0, 0, c.floorNumber);
      }
    }

    return out;
  }

  /**
   * Returns only root comments (excluding comments already folded under a loaded parent) for `归组` mode.
   */
  static buildGroupedRoots(comments: PostContent[], graph: NestedReplyGraph): PostContent[] {
    const out: PostContent[] = [];
    for (let i = 0; i < comments.length; i++) {
      const c = comments[i];
      if (c.floorNumber <= 0 || !graph.parentFloorByFloor.has(c.floorNumber)) {
        out.push(c);
      }
    }
    return out;
  }

  /**
   * Extracts referenced target floors (`#N`, `quote_ref`, `/post-...#N`) from a comment's AST.
   */
  static extractTargetFloors(cmt: PostContent): number[] {
    const found: number[] = [];
    const pushTarget = (n: number): void => {
      if (!isNaN(n) && n >= 0 && n < cmt.floorNumber && found.indexOf(n) < 0) {
        found.push(n);
      }
    };

    const inspectInlines = (inlines: InlineNode[] | undefined): void => {
      if (!inlines) {
        return;
      }
      for (let i = 0; i < inlines.length; i++) {
        const inl = inlines[i];
        if (inl.kind === 'quote_ref') {
          const n = NodeSeekSite.parseFloorNumber(inl.text || inl.url);
          if (n >= 0) {
            pushTarget(n);
          }
        } else if (inl.kind === 'link') {
          const m = /#(\d+)\b/.exec(inl.url || inl.text);
          if (m && m[1]) {
            pushTarget(parseInt(m[1], 10));
          }
        }
      }
    };

    const maxBlocks = Math.min(cmt.nodes.length, 3);
    for (let b = 0; b < maxBlocks; b++) {
      const node = cmt.nodes[b];
      inspectInlines(node.inlines);
      if (node.children && node.children.length > 0) {
        for (let ch = 0; ch < Math.min(node.children.length, 2); ch++) {
          inspectInlines(node.children[ch].inlines);
        }
      }
    }

    // Regex fallback on leading plain text (`@user #12 ...` or `#12 ...`)
    const flat = NestedReplies.flattenNodes(cmt.nodes, 200).trim();
    const leadingChunk = flat.slice(0, 80);
    const re = /(?:^|\s)(?:@[^\s#]+\s+)?#(\d+)\b/g;
    let match: RegExpExecArray | null = re.exec(leadingChunk);
    while (match !== null) {
      if (match[1]) {
        pushTarget(parseInt(match[1], 10));
      }
      match = re.exec(leadingChunk);
    }

    return found;
  }

  /**
   * Produces a clean reply preview starting from real message body text, stripping consecutive
   * leading `@user #N` / `#N` quote prefixes.
   */
  static cleanPreviewText(cmt: PostContent, maxLen: number = 96): string {
    let raw = NestedReplies.flattenNodes(cmt.nodes, 360).replace(/\s+/g, ' ').trim();
    // Strip consecutive leading `@xxx #12` / `@xxx` / `#12` reply headers
    let prev = '';
    while (raw !== prev) {
      prev = raw;
      raw = raw
        .replace(/^(?:@[^\s#:：,，]+\s*)?#\d+\s*[:：,，]?\s*/i, '')
        .replace(/^@[^\s#:：,，]+\s+(?=#\d+)/i, '')
        .trim();
    }
    if (raw.length === 0) {
      raw = '[图片 / 表情]';
    }
    return raw.length > maxLen ? `${raw.slice(0, maxLen)}…` : raw;
  }

  private static flattenNodes(nodes: RichNode[], limit: number): string {
    let out = '';
    const appendInlines = (inlines: InlineNode[] | undefined): void => {
      if (!inlines || out.length >= limit) {
        return;
      }
      for (let i = 0; i < inlines.length && out.length < limit; i++) {
        const inl = inlines[i];
        if (inl.kind === 'text' || inl.kind === 'link' || inl.kind === 'quote_ref') {
          out += `${inl.text} `;
        } else if (inl.kind === 'sticker') {
          out += '[表情] ';
        } else if (inl.kind === 'image') {
          out += '[图片] ';
        }
      }
    };

    for (let i = 0; i < nodes.length && out.length < limit; i++) {
      const n = nodes[i];
      if (n.kind === 'quote') {
        continue; // skip quoted block so preview starts from actual reply text
      }
      appendInlines(n.inlines);
      if (n.kind === 'code_block' && n.code.length > 0) {
        out += '[代码] ';
      } else if (n.kind === 'block_image') {
        out += '[图片] ';
      }
    }
    return out;
  }
}
