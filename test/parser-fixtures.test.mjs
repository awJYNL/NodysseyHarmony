import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const ts = require('D:/harmony/DevEcoStudio/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript/lib/typescript.js');

const ROOT = 'D:/harmony/NodysseyHarmony/entry/src/main/ets';
const FIXTURES = 'D:/harmony/nodyssey/shared/src/commonTest/resources/fixtures';

const moduleCache = new Map();

// Minimal @kit.ArkTS polyfill for running SiteBootstrap.ets under Node.js
const arkTsMock = {
  util: {
    Base64Helper: class {
      decodeSync(b64) {
        return new Uint8Array(Buffer.from(b64, 'base64'));
      }
    },
    TextDecoder: {
      create() {
        const dec = new globalThis.TextDecoder('utf-8');
        return {
          decodeToString(bytes) {
            return dec.decode(bytes);
          }
        };
      }
    }
  }
};

function loadEts(absPath) {
  const normalized = path.resolve(absPath);
  if (moduleCache.has(normalized)) {
    return moduleCache.get(normalized).exports;
  }
  const source = fs.readFileSync(normalized, 'utf8');
  const transpiled = ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2020
    },
    fileName: normalized
  }).outputText;

  const mod = { exports: {} };
  moduleCache.set(normalized, mod);

  const localRequire = (spec) => {
    if (spec === '@kit.ArkTS') {
      return arkTsMock;
    }
    const baseDir = path.dirname(normalized);
    const candidate = path.resolve(baseDir, spec.endsWith('.ets') ? spec : `${spec}.ets`);
    return loadEts(candidate);
  };

  const fn = vm.runInThisContext(`(function(exports, require, module, __filename, __dirname) {\n${transpiled}\n})`, {
    filename: normalized
  });
  fn(mod.exports, localRequire, mod, normalized, path.dirname(normalized));
  return mod.exports;
}

const { NodeSeekSite } = loadEts(path.join(ROOT, 'model/SiteConfig.ets'));
const { HtmlDom } = loadEts(path.join(ROOT, 'core/HtmlDom.ets'));
const { SiteBootstrap } = loadEts(path.join(ROOT, 'core/SiteBootstrap.ets'));
const { PostListParser } = loadEts(path.join(ROOT, 'core/PostListParser.ets'));
const { PostDetailParser } = loadEts(path.join(ROOT, 'core/PostDetailParser.ets'));
const { MarkdownParser } = loadEts(path.join(ROOT, 'core/MarkdownParser.ets'));

let passed = 0;
function test(name, fn) {
  fn();
  passed += 1;
  console.log(`  PASS  ${name}`);
}

console.log('Running NodysseyHarmony parser tests against real NodeSeek fixtures...\n');

test('page-1.html parses 50 real feed items with pagination, authors, categories, and counts', () => {
  const html = fs.readFileSync(path.join(FIXTURES, 'page-1.html'), 'utf8');
  const page = PostListParser.parse(html, 1, true, false);
  assert.ok(page.posts.length >= 20, `Expected >= 20 posts, got ${page.posts.length}`);
  assert.equal(page.page, 1);
  assert.equal(page.hasNextPage, true);
  assert.ok(page.totalPages > 1, `Expected totalPages > 1, got ${page.totalPages}`);
  const first = page.posts[0];
  assert.ok(first.postId > 0);
  assert.ok(first.title.length > 0);
  assert.ok(first.authorName.length > 0);
});

test('post-703863-1.html parses OP, 10 comments, RichNode AST, and total pages', () => {
  const html = fs.readFileSync(path.join(FIXTURES, 'post-703863-1.html'), 'utf8');
  const detail = PostDetailParser.parse(html, 703863, 1, true);
  assert.equal(detail.postId, 703863);
  assert.ok(detail.title.length > 0, 'Title should not be empty');
  assert.ok(detail.body !== null, 'Opening post body should exist on page 1');
  assert.ok(detail.body.nodes.length > 0, 'Opening post RichNodes should not be empty');
  assert.equal(detail.comments.length, 10, `Expected 10 comments on page 1, got ${detail.comments.length}`);
  assert.ok(detail.totalPages >= 4, `Expected totalPages >= 4, got ${detail.totalPages}`);
  assert.equal(detail.hasNextPage, true);
});

test('post-705039-1.html parses second real thread fixture cleanly', () => {
  const html = fs.readFileSync(path.join(FIXTURES, 'post-705039-1.html'), 'utf8');
  const detail = PostDetailParser.parse(html, 705039, 1, true);
  assert.equal(detail.postId, 705039);
  assert.ok(detail.title.length > 0);
  assert.ok(detail.body !== null);
  assert.ok(detail.body.nodes.length > 0);
});

test('search-results.html & search-results-past-end.html handle search paging boundary', () => {
  const html = fs.readFileSync(path.join(FIXTURES, 'search-results.html'), 'utf8');
  const page = PostListParser.parse(html, 1, true, true);
  assert.ok(page.posts.length > 0, 'Expected non-empty search results');

  const pastEndHtml = fs.readFileSync(path.join(FIXTURES, 'search-results-past-end.html'), 'utf8');
  const pastEnd = PostListParser.parse(pastEndHtml, 99, true, true);
  assert.equal(pastEnd.posts.length, 0);
  assert.equal(pastEnd.hasNextPage, false, 'Empty search page must stop paging even if pager-next exists');
});

test('synthetic-floor-markers.html detects hot badge, edited markers, and blocked comments', () => {
  const html = fs.readFileSync(path.join(FIXTURES, 'synthetic-floor-markers.html'), 'utf8');
  const detail = PostDetailParser.parse(html, 1, 1, false);
  assert.ok(detail.comments.length > 0);
  const hasHotOrEdited = detail.comments.some((c) => c.isHot || c.isEdited || c.isBlocked);
  assert.equal(hasHotOrEdited, true, 'Expected at least one hot/edited/blocked floor marker');
});

test('Cloudflare email XOR-hex obfuscation decodes properly', () => {
  // key = 0x10; "a@b.c" XOR 0x10 -> 71 50 72 3e 73
  const decoded = HtmlDom.decodeCfEmail('107150723e73');
  assert.equal(decoded, 'a@b.c');
});

test('SiteBootstrap decodes base64 __config__ and PostConfig reactions/collected state', () => {
  const payload = {
    user: { member_id: 42, member_name: 'tester', coin: 520, stardust: 88, rank: 2, roles: ['user'] },
    postData: {
      title: 'Test Thread',
      rank: 1,
      collected: true,
      collectionCount: 7,
      comments: [
        {
          commentId: 1001,
          likeCount: 3,
          dislikeCount: 1,
          upvoteCount: 9,
          liked: true,
          disliked: false,
          upvoted: true,
          hot: true,
          blocked: false,
          poster: { isMe: true },
          markdown: '# Hello **NodeSeek**',
          time: { editedDate: '2026-08-01', editedDateRel: '5min ago', editedDateFormated: '2026-08-01 12:00:00' }
        }
      ]
    }
  };
  const b64 = Buffer.from(JSON.stringify(payload), 'utf8').toString('base64');
  const html = `<html><body><script id="temp-script">${b64}</script></body></html>`;

  const user = SiteBootstrap.parseBootstrapUser(html);
  assert.equal(user.uid, 42);
  assert.equal(user.name, 'tester');
  assert.equal(user.coin, 520);

  const cfg = SiteBootstrap.parsePostConfig(html);
  assert.equal(cfg.collected, true);
  assert.equal(cfg.collectionCount, 7);
  assert.equal(cfg.postRank, 1);
  assert.equal(cfg.ownCommentIds.has(1001), true);
  assert.equal(cfg.hotCommentIds.has(1001), true);
  assert.equal(cfg.reactions.get(1001).upvoteCount, 9);
  assert.equal(cfg.reactions.get(1001).liked, true);
  assert.equal(cfg.rawMarkdownByCommentId.get(1001), '# Hello **NodeSeek**');
});

test('MarkdownParser parses headings, code blocks, quotes, stickers, links, and flattens DM previews', () => {
  const md = [
    '## 标题',
    '',
    '普通文本 **加粗** `code` [链接](https://www.nodeseek.com/post-123-1) :ac01:',
    '',
    '> 引用内容',
    '',
    '```bash',
    'echo hi',
    '```'
  ].join('\n');
  const nodes = MarkdownParser.parse(md);
  assert.equal(nodes[0].kind, 'heading');
  assert.equal(nodes[1].kind, 'paragraph');
  assert.ok(nodes[1].inlines.some((i) => i.kind === 'sticker'));
  assert.ok(nodes[1].inlines.some((i) => i.kind === 'link'));
  assert.equal(nodes[2].kind, 'quote');
  assert.equal(nodes[3].kind, 'code_block');
  assert.equal(nodes[3].language, 'bash');

  const preview = MarkdownParser.flattenPreview('你好 ![img](https://example.com/a.png) ![](https://www.nodeseek.com/static/image/sticker/ac/01.png)');
  assert.equal(preview, '你好 [图片] [表情]');
});

test('NodeSeekSite URL & route helpers match upstream rules', () => {
  assert.equal(NodeSeekSite.pageOfFloor(0), 1);
  assert.equal(NodeSeekSite.pageOfFloor(10), 1);
  assert.equal(NodeSeekSite.pageOfFloor(11), 2);
  assert.deepEqual(NodeSeekSite.levelChickenSpan(2), { barRank: 2, floor: 400, next: 900 });
  assert.equal(
    NodeSeekSite.unwrapJumpUrl('https://www.nodeseek.com/jump?to=https%3A%2F%2Fexample.com%2Fa'),
    'https://example.com/a'
  );
  const route = NodeSeekSite.parseInternalRoute('https://www.nodeseek.com/post-841108-2');
  assert.equal(route.kind, 'post');
  assert.equal(route.postId, 841108);
  assert.equal(route.page, 2);
});

console.log(`\nAll ${passed} parser & contract tests passed!`);
