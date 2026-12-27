import pasteboard from '@ohos.pasteboard';
import promptAction from '@ohos.promptAction';
import { InlineNode, MagicTabItem, RichNode } from '../model/RichNode';
import { TerminalThemeMode, ThemePreset, VoteItemModel, VoteModel } from '../model/ForumModels';
import { AppPalette } from '../theme/AppTheme';
import { ForumRepository } from '../services/ForumRepository';
import { SiteException } from '../model/SiteError';
import { EchImageLoader } from '../services/EchImageLoader';
import { NodeSeekSite } from '../model/SiteConfig';

/**
 * Native ArkUI renderer for NodeSeek RichNode AST (paragraphs, headings, inline links/stickers/
 * quote-ref floor jumps, block images, code blocks with copy, blockquotes, collapsible folds,
 * interactive magic tabs, scrollable tables, and live votes).
 */
@Component
export struct RichContentView {
  @Prop @Watch('onNodesChanged') nodes: RichNode[] = [];
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @Prop compact: boolean = false;
  @State inlineUriVersion: number = 0;
  onLinkClick?: (url: string) => void;
  onImageClick?: (url: string) => void;
  onQuoteFloorClick?: (floor: string) => void;

  private readonly resolvedInlineMap: Map<string, string> = new Map<string, string>();
  private resolveSeq: number = 0;

  aboutToAppear(): void {
    this.prefetchOwnInlineImages();
  }

  onNodesChanged(): void {
    this.prefetchOwnInlineImages();
  }

  private collectOwnInlineUrls(list: RichNode[], out: string[]): void {
    for (let i = 0; i < list.length; i++) {
      const n = list[i];
      if (n.inlines && n.inlines.length > 0) {
        for (let j = 0; j < n.inlines.length; j++) {
          const inl = n.inlines[j];
          if ((inl.kind === 'sticker' || inl.kind === 'image') && inl.url.length > 0 && NodeSeekSite.isOwnSiteUrl(inl.url)) {
            if (out.indexOf(inl.url) < 0) {
              out.push(inl.url);
            }
          }
        }
      }
      if (n.tableRows && n.tableRows.length > 0) {
        for (let r = 0; r < n.tableRows.length; r++) {
          const row = n.tableRows[r];
          for (let c = 0; c < row.length; c++) {
            const cell = row[c];
            for (let k = 0; k < cell.length; k++) {
              const inl = cell[k];
              if ((inl.kind === 'sticker' || inl.kind === 'image') && inl.url.length > 0 && NodeSeekSite.isOwnSiteUrl(inl.url)) {
                if (out.indexOf(inl.url) < 0) {
                  out.push(inl.url);
                }
              }
            }
          }
        }
      }
    }
  }

  private prefetchOwnInlineImages(): void {
    const urls: string[] = [];
    this.collectOwnInlineUrls(this.nodes, urls);
    if (urls.length === 0) {
      return;
    }
    const seq = ++this.resolveSeq;
    const loader = EchImageLoader.getInstance();
    let changed = false;
    for (let i = 0; i < urls.length; i++) {
      const u = urls[i];
      const cached = loader.peekCachedUri(u);
      if (cached.length > 0) {
        if (this.resolvedInlineMap.get(u) !== cached) {
          this.resolvedInlineMap.set(u, cached);
          changed = true;
        }
      } else {
        void loader.resolveImageUri(u).then((localUri: string) => {
          if (seq !== this.resolveSeq || localUri.length === 0) {
            return;
          }
          if (this.resolvedInlineMap.get(u) !== localUri) {
            this.resolvedInlineMap.set(u, localUri);
            this.inlineUriVersion += 1;
          }
        });
      }
    }
    if (changed) {
      this.inlineUriVersion += 1;
    }
  }

  private resolveInlineUri(url: string): string {
    if (!NodeSeekSite.isOwnSiteUrl(url)) {
      return url;
    }
    return this.resolvedInlineMap.get(url) ?? EchImageLoader.getInstance().peekCachedUri(url);
  }

  private measureCellChars(cell: InlineNode[]): number {
    let units = 0;
    for (let i = 0; i < cell.length; i++) {
      const inl = cell[i];
      if (inl.kind === 'sticker') {
        units += 3;
      } else if (inl.kind === 'image') {
        units += 8;
      } else if (inl.text && inl.text.length > 0) {
        for (let k = 0; k < inl.text.length; k++) {
          const code = inl.text.charCodeAt(k);
          units += code > 0x7f ? 1.8 : 1.0;
        }
      }
    }
    return units;
  }

  private computeTableColWidths(rows: InlineNode[][][]): number[] {
    let colCount = 0;
    for (let r = 0; r < rows.length; r++) {
      if (rows[r].length > colCount) {
        colCount = rows[r].length;
      }
    }
    if (colCount === 0) {
      return [];
    }
    const minW = colCount <= 2 ? 148 : 88;
    const maxW = colCount <= 2 ? 220 : 196;
    const widths: number[] = [];
    for (let c = 0; c < colCount; c++) {
      let maxUnits = 0;
      for (let r = 0; r < rows.length; r++) {
        if (c < rows[r].length) {
          const u = this.measureCellChars(rows[r][c]);
          if (u > maxUnits) {
            maxUnits = u;
          }
        }
      }
      const estimated = Math.round(maxUnits * 8.2 * this.fontScale + 24);
      widths.push(Math.max(minW, Math.min(maxW, estimated)));
    }
    return widths;
  }

  private sumWidths(widths: number[]): number {
    let total = 0;
    for (let i = 0; i < widths.length; i++) {
      total += widths[i];
    }
    return total;
  }

  private colWidthAt(rows: InlineNode[][][], idx: number): number {
    const widths = this.computeTableColWidths(rows);
    return idx < widths.length ? widths[idx] : 110;
  }

  private tableTotalWidth(rows: InlineNode[][][]): number {
    return this.sumWidths(this.computeTableColWidths(rows));
  }

  build() {
    Column({ space: this.compact ? 6 : 10 }) {
      ForEach(this.nodes, (node: RichNode, idx: number) => {
        this.renderNode(node)
      }, (_node: RichNode, idx: number) => `rn_${idx}_${this.nodes.length}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  renderNode(node: RichNode) {
    if (node.kind === 'paragraph') {
      this.renderInlinesBlock(node.inlines, (this.compact ? 13 : 15) * this.fontScale, FontWeight.Regular)
    } else if (node.kind === 'heading') {
      this.renderInlinesBlock(
        node.inlines,
        (node.level <= 2 ? 18 : 16) * this.fontScale,
        FontWeight.Bold
      )
    } else if (node.kind === 'block_image') {
      if (node.url.length > 0) {
        EchBlockImageView({
          imageUrl: node.url,
          placeholderBg: this.palette.surfaceElevated,
          onTap: () => {
            if (this.onImageClick) {
              this.onImageClick(node.url);
            }
          }
        })
      }
    } else if (node.kind === 'code_block') {
      CodeBlockCard({
        code: node.code,
        language: node.language,
        palette: this.palette,
        fontScale: this.fontScale
      })
    } else if (node.kind === 'quote') {
      Row() {
        Column()
          .width(3)
          .constraintSize({ minHeight: 22 })
          .backgroundColor(this.palette.quoteBar)
          .borderRadius(2)
        Column({ space: 6 }) {
          RichContentView({
            nodes: node.children,
            palette: this.palette,
            fontScale: this.fontScale * 0.94,
            compact: true,
            onLinkClick: this.onLinkClick,
            onImageClick: this.onImageClick,
            onQuoteFloorClick: this.onQuoteFloorClick
          })
        }
        .layoutWeight(1)
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .backgroundColor(this.palette.quoteBg)
      .border({ width: 0.6, color: this.palette.border })
      .borderRadius(10)
      .padding({ left: 6 })
    } else if (node.kind === 'list_block') {
      Column({ space: 6 }) {
        ForEach(node.listItems, (itemNodes: RichNode[], idx: number) => {
          Row({ space: 8 }) {
            Text(node.ordered ? `${idx + 1}.` : '•')
              .fontSize(14 * this.fontScale)
              .fontColor(this.palette.textSecondary)
              .margin({ top: 1 })
            Column() {
              RichContentView({
                nodes: itemNodes,
                palette: this.palette,
                fontScale: this.fontScale,
                compact: this.compact,
                onLinkClick: this.onLinkClick,
                onImageClick: this.onImageClick,
                onQuoteFloorClick: this.onQuoteFloorClick
              })
            }
            .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        }, (_item: RichNode[], idx: number) => `li_${idx}`)
      }
      .width('100%')
      .padding({ left: 4 })
    } else if (node.kind === 'table') {
      Column({ space: 4 }) {
        if (this.tableTotalWidth(node.tableRows) > 310) {
          Text('← 左右滑动查看完整表格 →')
            .fontSize(10.5)
            .fontColor(this.palette.textMuted)
            .width('100%')
        }
        Scroll() {
          Column() {
            ForEach(node.tableRows, (row: InlineNode[][], rIdx: number) => {
              Row() {
                ForEach(row, (cell: InlineNode[], cIdx: number) => {
                  Column() {
                    this.renderInlinesBlock(
                      cell,
                      12.5 * this.fontScale,
                      rIdx === 0 ? FontWeight.Bold : FontWeight.Regular
                    )
                  }
                  .width(this.colWidthAt(node.tableRows, cIdx))
                  .alignItems(HorizontalAlign.Start)
                  .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                  .border({ width: { right: 0.5, bottom: 0.5 }, color: this.palette.border })
                }, (_c: InlineNode[], cIdx: number) => `tc_${rIdx}_${cIdx}`)
              }
              .width(this.tableTotalWidth(node.tableRows))
              .alignItems(VerticalAlign.Top)
              .backgroundColor(rIdx === 0 ? this.palette.surfaceElevated : this.palette.surface)
            }, (_r: InlineNode[][], rIdx: number) => `tr_${rIdx}`)
          }
          .width(this.tableTotalWidth(node.tableRows))
          .alignItems(HorizontalAlign.Start)
          .border({ width: 0.6, color: this.palette.border })
          .borderRadius(10)
          .clip(true)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
        .align(Alignment.TopStart)
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    } else if (node.kind === 'fold') {
      FoldBlockView({
        title: node.title,
        childrenNodes: node.children,
        initialOpen: node.open,
        palette: this.palette,
        fontScale: this.fontScale,
        onLinkClick: this.onLinkClick,
        onImageClick: this.onImageClick,
        onQuoteFloorClick: this.onQuoteFloorClick
      })
    } else if (node.kind === 'tabs') {
      MagicTabsBlockView({
        tabs: node.tabs,
        palette: this.palette,
        fontScale: this.fontScale,
        onLinkClick: this.onLinkClick,
        onImageClick: this.onImageClick,
        onQuoteFloorClick: this.onQuoteFloorClick
      })
    } else if (node.kind === 'divider') {
      Divider()
        .color(this.palette.divider)
        .strokeWidth(0.8)
        .margin({ top: 4, bottom: 4 })
    } else if (node.kind === 'vote_placeholder') {
      VoteBlockCard({
        voteId: node.voteId,
        palette: this.palette,
        fontScale: this.fontScale
      })
    } else if (node.kind === 'stardust_receive') {
      Row({ space: 10 }) {
        Text('⭐')
          .fontSize(20)
        Column({ space: 2 }) {
          Text('星辰收款码')
            .fontSize(14 * this.fontScale)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.textPrimary)
          Text(`收款人 UID ${node.stardustMemberId}${node.stardustAmount > 0 ? ` · ${node.stardustAmount} 星辰` : ''}`)
            .fontSize(12)
            .fontColor(this.palette.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding(12)
      .backgroundColor(this.palette.badgeGoldSoft)
      .borderRadius(12)
    }
  }

  @Builder
  renderInlinesBlock(inlines: InlineNode[], fontSize: number, baseWeight: FontWeight) {
    Text() {
      ForEach(inlines, (inl: InlineNode, idx: number) => {
        if (inl.kind === 'line_break') {
          Span('\n')
        } else if (inl.kind === 'sticker') {
          if (this.resolveInlineUri(inl.url).length > 0) {
            ImageSpan(this.resolveInlineUri(inl.url))
              .width(24)
              .height(24)
              .objectFit(ImageFit.Contain)
              .verticalAlign(ImageSpanAlignment.CENTER)
          }
        } else if (inl.kind === 'image') {
          if (this.resolveInlineUri(inl.url).length > 0) {
            ImageSpan(this.resolveInlineUri(inl.url))
              .height(96)
              .objectFit(ImageFit.Contain)
              .verticalAlign(ImageSpanAlignment.CENTER)
              .onClick(() => {
                if (this.onImageClick) {
                  this.onImageClick(inl.url);
                }
              })
          }
        } else if (inl.kind === 'quote_ref') {
          Span(` @${inl.name} ${inl.floor} `)
            .fontSize(fontSize * 0.88)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.accentText)
            .textBackgroundStyle({ color: this.palette.accentSoft, radius: 6 })
            .onClick(() => {
              if (this.onQuoteFloorClick) {
                this.onQuoteFloorClick(inl.floor);
              }
            })
        } else if (inl.kind === 'link') {
          Span(inl.text)
            .fontSize(fontSize)
            .fontWeight(inl.style.bold ? FontWeight.Bold : baseWeight)
            .fontStyle(inl.style.italic ? FontStyle.Italic : FontStyle.Normal)
            .fontColor(this.palette.accent)
            .decoration({
              type: inl.style.strikethrough ? TextDecorationType.LineThrough : TextDecorationType.Underline,
              color: this.palette.accent
            })
            .onClick(() => {
              if (this.onLinkClick) {
                this.onLinkClick(inl.url);
              }
            })
        } else {
          Span(inl.text)
            .fontSize(inl.style.code ? fontSize * 0.9 : fontSize)
            .fontWeight(inl.style.bold ? FontWeight.Bold : baseWeight)
            .fontStyle(inl.style.italic ? FontStyle.Italic : FontStyle.Normal)
            .fontColor(inl.style.code ? this.palette.accentText : this.palette.textPrimary)
            .decoration({
              type: inl.style.strikethrough ? TextDecorationType.LineThrough : TextDecorationType.None
            })
            .textBackgroundStyle(
              inl.style.code ? { color: this.palette.surfaceMuted, radius: 4 } : undefined
            )
        }
      }, (_inl: InlineNode, idx: number) => `in_${idx}_${inlines.length}_${this.inlineUriVersion}`)
    }
    .lineHeight(fontSize * 1.55)
    .width('100%')
    .copyOption(CopyOptions.LocalDevice)
  }
}

@Component
struct CodeBlockCard {
  @Prop code: string = '';
  @Prop language: string = '';
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;

  @StorageProp('terminalTheme') terminalTheme: TerminalThemeMode = 'follow';
  @StorageProp('appThemePreset') appThemePreset: ThemePreset = 'classic';

  private isLightTerminal(): boolean {
    if (this.terminalTheme === 'light') {
      return true;
    }
    if (this.terminalTheme === 'dark') {
      return false;
    }
    return this.appThemePreset === 'ink_paper' && !this.palette.isDark;
  }

  private copyCode(): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.code);
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制代码' });
    } catch (_e) {
      promptAction.showToast({ message: '复制失败' });
    }
  }

  build() {
    Column() {
      Row() {
        Text(this.language.length > 0 ? this.language : 'CODE')
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor(this.isLightTerminal() ? '#475569' : '#9AA6B6')
        Blank()
        Text('复制')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isLightTerminal() ? '#006874' : '#8CD7E8')
          .padding({ left: 8, right: 4, top: 2, bottom: 2 })
          .onClick(() => this.copyCode())
      }
      .width('100%')
      .padding({ left: 12, right: 10, top: 7, bottom: 6 })
      .backgroundColor(this.isLightTerminal() ? '#E9EFF5' : '#1F2631')

      Scroll() {
        Text(this.code)
          .fontSize(12.5 * this.fontScale)
          .fontColor(this.isLightTerminal() ? '#0F172A' : '#E6EDF3')
          .fontFamily('monospace')
          .lineHeight(19 * this.fontScale)
          .padding(12)
          .copyOption(CopyOptions.LocalDevice)
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .align(Alignment.TopStart)
    }
    .width('100%')
    .backgroundColor(this.isLightTerminal() ? '#F8FAFC' : '#161B22')
    .border({ width: 0.7, color: this.isLightTerminal() ? '#22000000' : '#1AFFFFFF' })
    .borderRadius(12)
    .clip(true)
  }
}

@Component
struct FoldBlockView {
  @Prop title: string = '';
  @Prop childrenNodes: RichNode[] = [];
  @Prop initialOpen: boolean = false;
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @State isOpen: boolean = false;
  onLinkClick?: (url: string) => void;
  onImageClick?: (url: string) => void;
  onQuoteFloorClick?: (floor: string) => void;

  aboutToAppear(): void {
    this.isOpen = this.initialOpen;
  }

  build() {
    Column() {
      Row() {
        Text(this.isOpen ? '▾' : '▸')
          .fontSize(14)
          .fontColor(this.palette.accent)
          .margin({ right: 8 })
        Text(this.title || '折叠内容')
          .fontSize(14 * this.fontScale)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .onClick(() => {
        this.isOpen = !this.isOpen;
      })

      if (this.isOpen) {
        Divider().color(this.palette.divider)
        Column() {
          RichContentView({
            nodes: this.childrenNodes,
            palette: this.palette,
            fontScale: this.fontScale,
            compact: false,
            onLinkClick: this.onLinkClick,
            onImageClick: this.onImageClick,
            onQuoteFloorClick: this.onQuoteFloorClick
          })
        }
        .padding(12)
      }
    }
    .width('100%')
    .backgroundColor(this.palette.surfaceElevated)
    .borderRadius(12)
    .border({ width: 0.6, color: this.palette.border })
  }
}

@Component
struct MagicTabsBlockView {
  @Prop tabs: MagicTabItem[] = [];
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @State activeIndex: number = 0;
  onLinkClick?: (url: string) => void;
  onImageClick?: (url: string) => void;
  onQuoteFloorClick?: (floor: string) => void;

  build() {
    Column({ space: 10 }) {
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.tabs, (tab: MagicTabItem, idx: number) => {
            Text(tab.title || `Tab ${idx + 1}`)
              .fontSize(13)
              .fontWeight(this.activeIndex === idx ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.activeIndex === idx ? this.palette.accentOnSolid : this.palette.textSecondary)
              .backgroundColor(this.activeIndex === idx ? this.palette.accent : this.palette.surfaceMuted)
              .borderRadius(14)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .onClick(() => {
                this.activeIndex = idx;
              })
          }, (_t: MagicTabItem, idx: number) => `mtab_${idx}`)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      if (this.tabs.length > 0 && this.activeIndex < this.tabs.length) {
        RichContentView({
          nodes: this.tabs[this.activeIndex].children,
          palette: this.palette,
          fontScale: this.fontScale,
          compact: false,
          onLinkClick: this.onLinkClick,
          onImageClick: this.onImageClick,
          onQuoteFloorClick: this.onQuoteFloorClick
        })
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.palette.surfaceElevated)
    .borderRadius(12)
    .border({ width: 0.6, color: this.palette.border })
  }
}

@Component
struct VoteBlockCard {
  @Prop voteId: number = 0;
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @State vote: VoteModel | null = null;
  @State loading: boolean = true;
  @State errorText: string = '';
  @State selectedIds: number[] = [];
  @State submitting: boolean = false;

  aboutToAppear(): void {
    void this.loadVote();
  }

  private async loadVote(): Promise<void> {
    this.loading = true;
    this.errorText = '';
    try {
      this.vote = await ForumRepository.getInstance().fetchVote(this.voteId);
    } catch (e) {
      this.errorText = SiteException.toUserMessage(e as Error);
    } finally {
      this.loading = false;
    }
  }

  private toggleSelect(id: number): void {
    if (!this.vote || this.vote.locked || this.vote.hasVoted) {
      return;
    }
    if (this.vote.multiple) {
      const idx = this.selectedIds.indexOf(id);
      if (idx >= 0) {
        this.selectedIds = this.selectedIds.filter((x: number) => x !== id);
      } else {
        this.selectedIds = [...this.selectedIds, id];
      }
    } else {
      this.selectedIds = [id];
    }
  }

  private async submit(): Promise<void> {
    if (this.selectedIds.length === 0 || this.submitting) {
      return;
    }
    this.submitting = true;
    try {
      await ForumRepository.getInstance().submitVote(this.selectedIds);
      promptAction.showToast({ message: '投票成功' });
      this.selectedIds = [];
      await this.loadVote();
    } catch (e) {
      promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
    } finally {
      this.submitting = false;
    }
  }

  build() {
    Column({ space: 10 }) {
      if (this.loading) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(this.palette.accent)
          Text(`正在加载投票 #${this.voteId}...`)
            .fontSize(13)
            .fontColor(this.palette.textSecondary)
        }
      } else if (this.errorText.length > 0 || !this.vote) {
        Row() {
          Text(this.errorText || `无法加载投票 #${this.voteId}`)
            .fontSize(13)
            .fontColor(this.palette.textSecondary)
            .layoutWeight(1)
          Text('重试')
            .fontSize(13)
            .fontColor(this.palette.accent)
            .onClick(() => {
              void this.loadVote();
            })
        }
        .width('100%')
      } else {
        Row() {
          Text(`📊 ${this.vote.title}`)
            .fontSize(15 * this.fontScale)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.textPrimary)
            .layoutWeight(1)
          Text(this.vote.locked ? '已锁定' : (this.vote.multiple ? '多选' : '单选'))
            .fontSize(11)
            .fontColor(this.palette.accentText)
            .backgroundColor(this.palette.accentSoft)
            .borderRadius(8)
            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
        }
        .width('100%')

        ForEach(this.vote.items, (item: VoteItemModel) => {
          Row({ space: 8 }) {
            Text(this.selectedIds.indexOf(item.id) >= 0 || item.voted ? '◉' : '○')
              .fontSize(14)
              .fontColor(this.selectedIds.indexOf(item.id) >= 0 || item.voted ? this.palette.accent : this.palette.textMuted)
            Text(item.text)
              .fontSize(13.5 * this.fontScale)
              .fontColor(this.palette.textPrimary)
              .layoutWeight(1)
            if (this.vote && (this.vote.hasVoted || this.vote.locked)) {
              Text(`${item.count} 票`)
                .fontSize(12)
                .fontColor(this.palette.textSecondary)
            }
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .backgroundColor(
            this.selectedIds.indexOf(item.id) >= 0 || item.voted
              ? this.palette.accentSoft
              : this.palette.surface
          )
          .borderRadius(10)
          .onClick(() => this.toggleSelect(item.id))
        }, (item: VoteItemModel) => `vi_${item.id}`)

        if (!this.vote.locked && !this.vote.hasVoted) {
          Button(this.submitting ? '提交中...' : '提交投票')
            .height(36)
            .fontSize(13.5)
            .fontColor(this.palette.accentOnSolid)
            .backgroundColor(this.selectedIds.length > 0 ? this.palette.accent : this.palette.surfaceMuted)
            .borderRadius(18)
            .enabled(this.selectedIds.length > 0 && !this.submitting)
            .onClick(() => {
              void this.submit();
            })
        } else if (this.vote.totalVotes > 0) {
          Text(`共 ${this.vote.totalVotes} 票`)
            .fontSize(12)
            .fontColor(this.palette.textMuted)
        }
      }
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.palette.surfaceElevated)
    .borderRadius(14)
    .border({ width: 0.6, color: this.palette.border })
  }
}

@Component
struct EchBlockImageView {
  @Prop @Watch('onUrlChange') imageUrl: string = '';
  @Prop placeholderBg: string = '#F2F7F7';
  @State displayUri: string = '';
  onTap?: () => void;

  private seq: number = 0;

  aboutToAppear(): void {
    this.resolve();
  }

  onUrlChange(): void {
    this.resolve();
  }

  private resolve(): void {
    const url = this.imageUrl.trim();
    const mySeq = ++this.seq;
    if (url.length === 0) {
      this.displayUri = '';
      return;
    }
    if (!NodeSeekSite.isOwnSiteUrl(url)) {
      this.displayUri = url;
      return;
    }
    const cached = EchImageLoader.getInstance().peekCachedUri(url);
    if (cached.length > 0) {
      this.displayUri = cached;
      return;
    }
    this.displayUri = '';
    void EchImageLoader.getInstance().resolveImageUri(url).then((uri: string) => {
      if (mySeq === this.seq && uri.length > 0) {
        this.displayUri = uri;
      }
    });
  }

  build() {
    if (this.displayUri.length > 0) {
      Image(this.displayUri)
        .width('100%')
        .constraintSize({ maxHeight: 320 })
        .objectFit(ImageFit.Contain)
        .borderRadius(12)
        .backgroundColor(this.placeholderBg)
        .onClick(() => {
          if (this.onTap) {
            this.onTap();
          }
        })
    } else {
      Row() {
        LoadingProgress().width(20).height(20).color('#006874')
      }
      .width('100%')
      .height(120)
      .borderRadius(12)
      .backgroundColor(this.placeholderBg)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
    }
  }
}
