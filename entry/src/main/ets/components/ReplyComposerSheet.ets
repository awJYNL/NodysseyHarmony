import promptAction from '@ohos.promptAction';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { AppPalette } from '../theme/AppTheme';
import { NodeSeekSite, StickerGroupDef } from '../model/SiteConfig';
import { MarkdownParser } from '../core/MarkdownParser';
import { LocalStoreService } from '../services/LocalStoreService';
import { HostedImageItem, ImageHostService } from '../services/ImageHostService';
import { EchImageLoader } from '../services/EchImageLoader';
import { RichContentView } from './RichContentView';

type ComposerToolPanel = 'none' | 'emoji' | 'mention' | 'imagehost';

@Component
struct StickerThumbItem {
  @Prop stickerUrl: string = '';
  @State localUri: string = '';
  onPick?: () => void;

  aboutToAppear(): void {
    const loader = EchImageLoader.getInstance();
    const cached = loader.peekCachedUri(this.stickerUrl);
    if (cached.length > 0) {
      this.localUri = cached;
      return;
    }
    void loader.resolveImageUri(this.stickerUrl).then((uri: string) => {
      if (uri.length > 0) {
        this.localUri = uri;
      }
    });
  }

  build() {
    Stack() {
      if (this.localUri.length > 0) {
        Image(this.localUri)
          .width(34)
          .height(34)
          .objectFit(ImageFit.Contain)
      } else {
        Column()
          .width(28)
          .height(28)
          .borderRadius(6)
          .backgroundColor('#14000000')
      }
    }
    .width(44)
    .height(44)
    .borderRadius(10)
    .onClick(() => {
      if (this.onPick) {
        this.onPick();
      }
    })
  }
}

/**
 * Collapsible bottom reply composer sheet modeled on Nodyssey's expanded comment bar:
 * - Drag handle, close button, dynamic reply title, live Markdown preview toggle, publish pill
 * - 9-tool rounded formatting & media bar:
 *   Album Upload | ImageHost Library/URL | Emoji & Stickers | @ Mention | Bold | Link | Quote | Code | List
 * - Automatic per-thread comment draft persistence
 */
@Component
export struct ReplyComposerSheet {
  @Prop postId: number = 0;
  @Prop editCommentId: number = 0;
  @Prop replyToFloor: number = 0;
  @Prop replyToAuthor: string = '';
  @Prop initialBody: string = '';
  @Prop mentionCandidates: string[] = [];
  @Prop tokens: ThemeTokens;
  @Prop legacyPalette: AppPalette;
  @Prop fontScale: number = 1.0;

  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;

  @State textBody: string = '';
  @State showPreview: boolean = false;
  @State activePanel: ComposerToolPanel = 'none';
  @State stickerTabIndex: number = 0; // 0 = Unicode Emoji, 1..3 = NodeSeek Sticker Groups
  @State submitting: boolean = false;
  @State uploadingImage: boolean = false;
  @State hostedImages: HostedImageItem[] = [];
  @State loadingHostedImages: boolean = false;
  @State manualImageUrl: string = '';

  onSubmit?: (body: string, editCommentId: number) => Promise<void>;
  onClose?: () => void;
  onOpenImageHost?: () => void;

  aboutToAppear(): void {
    if (this.initialBody.length > 0) {
      this.textBody = this.initialBody;
    } else if (this.editCommentId === 0) {
      void this.loadDraftOrPrefix();
    }
  }

  private async loadDraftOrPrefix(): Promise<void> {
    const prefix = this.replyToFloor > 0 && this.replyToAuthor.length > 0
      ? `@${this.replyToAuthor} #${this.replyToFloor} `
      : '';
    const draft = await LocalStoreService.getInstance().getCommentDraft(this.postId);
    if (draft && draft.body.trim().length > 0) {
      if (prefix.length > 0 && draft.body.indexOf(prefix.trim()) < 0) {
        this.textBody = `${prefix}${draft.body}`;
      } else {
        this.textBody = draft.body;
      }
      return;
    }
    if (prefix.length > 0) {
      this.textBody = prefix;
    }
  }

  private saveDraftNow(): void {
    if (this.editCommentId > 0 || this.postId <= 0) {
      return;
    }
    const trimmed = this.textBody.trim();
    if (trimmed.length === 0) {
      void LocalStoreService.getInstance().clearCommentDraft(this.postId);
      return;
    }
    void LocalStoreService.getInstance().saveCommentDraft({
      postId: this.postId,
      body: this.textBody,
      replyToFloor: this.replyToFloor,
      replyToAuthor: this.replyToAuthor,
      savedAt: Date.now()
    });
  }

  private insertSnippet(snippet: string): void {
    this.textBody = `${this.textBody}${snippet}`;
    this.saveDraftNow();
  }

  private togglePanel(panel: ComposerToolPanel): void {
    if (this.activePanel === panel) {
      this.activePanel = 'none';
      return;
    }
    this.activePanel = panel;
    if (panel === 'imagehost') {
      void this.loadHostedImages();
    }
  }

  private async handlePickAndUploadImage(): Promise<void> {
    if (this.uploadingImage) {
      return;
    }
    const imgService = ImageHostService.getInstance();
    await imgService.ensureInitialized();
    if (!imgService.isConfigured()) {
      this.saveDraftNow();
      try {
        promptAction.showToast({ message: '请先连接图床，草稿已自动保存' });
      } catch (_e) {
        // ignore
      }
      if (this.onOpenImageHost) {
        if (this.onClose) {
          this.onClose();
        }
        this.onOpenImageHost();
      }
      return;
    }
    this.uploadingImage = true;
    try {
      const item = await imgService.pickAndUploadImage();
      if (item) {
        const md = `![${item.fileName || 'image'}](${item.url})`;
        this.textBody = this.textBody.length > 0 ? `${this.textBody}\n${md}\n` : `${md}\n`;
        this.saveDraftNow();
        try {
          promptAction.showToast({ message: '图片已上传并插入回复' });
        } catch (_e) {
          // ignore
        }
      }
    } catch (e) {
      try {
        promptAction.showToast({ message: `上传失败：${(e as Error).message || String(e)}` });
      } catch (_e) {
        // ignore
      }
    } finally {
      this.uploadingImage = false;
    }
  }

  private async loadHostedImages(): Promise<void> {
    if (this.loadingHostedImages) {
      return;
    }
    const imgService = ImageHostService.getInstance();
    await imgService.ensureInitialized();
    if (!imgService.isConfigured()) {
      this.hostedImages = [];
      return;
    }
    const meta = ImageHostService.getMeta(imgService.getActiveProvider());
    if (!meta.browsable) {
      this.hostedImages = [];
      return;
    }
    this.loadingHostedImages = true;
    try {
      const list = await imgService.listImages();
      this.hostedImages = list.slice(0, 18);
    } catch (_e) {
      this.hostedImages = [];
    } finally {
      this.loadingHostedImages = false;
    }
  }

  private buildStickerUrls(group: StickerGroupDef): string[] {
    const urls: string[] = [];
    const maxCount = Math.min(group.count, 36);
    for (let i = 1; i <= maxCount; i++) {
      const code = `${group.prefix}${String(i).padStart(group.padWidth, '0')}`;
      urls.push(NodeSeekSite.stickerUrl(group.groupDir, code, group.extension));
    }
    return urls;
  }

  private async handleSend(): Promise<void> {
    const trimmed = this.textBody.trim();
    if (trimmed.length === 0 || this.submitting || !this.onSubmit) {
      return;
    }
    this.submitting = true;
    try {
      await this.onSubmit(trimmed, this.editCommentId);
      if (this.editCommentId === 0) {
        await LocalStoreService.getInstance().clearCommentDraft(this.postId);
      }
      this.textBody = '';
    } finally {
      this.submitting = false;
    }
  }

  private headerTitle(): string {
    if (this.editCommentId > 0) {
      return '编辑评论';
    }
    if (this.replyToFloor > 0 && this.replyToAuthor.length > 0) {
      return `回复 #${this.replyToFloor} @${this.replyToAuthor}`;
    }
    return '回复';
  }

  private closeSheet(): void {
    this.saveDraftNow();
    if (this.onClose) {
      this.onClose();
    }
  }

  build() {
    Column({ space: 10 }) {
      // Top drag handle bar
      Row() {
        Column()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.tokens.borderSubtle)
      }
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .padding({ top: 4, bottom: 2 })

      // Header row: [×] [回复] ... [👁] [✈ 发布]
      Row({ space: 10 }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(18)
            .fontColor([this.tokens.textPrimary])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .onClick(() => this.closeSheet())

        Text(this.headerTitle())
          .fontSize(16.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        // Markdown live preview toggle (eye icon)
        Stack() {
          SymbolGlyph($r('sys.symbol.eye'))
            .fontSize(19)
            .fontColor([this.showPreview ? this.tokens.brandPrimary : this.tokens.textSecondary])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor(this.showPreview ? this.tokens.brandSoft : Color.Transparent)
        .onClick(() => {
          this.showPreview = !this.showPreview;
        })

        // Publish pill button
        Row({ space: 5 }) {
          if (this.submitting) {
            LoadingProgress()
              .width(15)
              .height(15)
              .color(this.tokens.brandOnSolid)
          } else {
            SymbolGlyph($r('sys.symbol.paperplane'))
              .fontSize(14.5)
              .fontColor([
                this.textBody.trim().length > 0
                  ? this.tokens.brandOnSolid
                  : this.tokens.textMuted
              ])
          }
          Text(this.submitting ? '发布中' : (this.editCommentId > 0 ? '保存' : '发布'))
            .fontSize(13.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(
              this.textBody.trim().length > 0
                ? this.tokens.brandOnSolid
                : this.tokens.textMuted
            )
        }
        .height(36)
        .padding({ left: 15, right: 16 })
        .borderRadius(18)
        .backgroundColor(
          this.textBody.trim().length > 0
            ? this.tokens.brandPrimary
            : this.tokens.bgElevated
        )
        .onClick(() => {
          void this.handleSend();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Editor OR Live Markdown Preview
      if (this.showPreview) {
        Scroll() {
          RichContentView({
            nodes: MarkdownParser.parse(this.textBody.trim().length > 0 ? this.textBody : '（暂无预览内容）'),
            palette: this.legacyPalette,
            fontScale: this.fontScale
          })
        }
        .width('100%')
        .height(145)
        .padding(12)
        .backgroundColor(this.tokens.bgPage)
        .borderRadius(14)
        .align(Alignment.TopStart)
      } else {
        TextArea({ placeholder: '写下你的回复...', text: this.textBody })
          .width('100%')
          .height(145)
          .fontSize(15)
          .lineHeight(22)
          .fontColor(this.tokens.textPrimary)
          .placeholderColor(this.tokens.textMuted)
          .backgroundColor(Color.Transparent)
          .padding({ left: 6, right: 6, top: 4, bottom: 4 })
          .onChange((val: string) => {
            this.textBody = val;
            this.saveDraftNow();
          })
      }

      // 9-tool rounded pill formatting & media toolbar (matching Nodyssey screenshot)
      Row() {
        // 1. Local album photo upload
        Stack() {
          if (this.uploadingImage) {
            LoadingProgress().width(18).height(18).color(this.tokens.brandPrimary)
          } else {
            SymbolGlyph($r('sys.symbol.picture'))
              .fontSize(19)
              .fontColor([this.tokens.textPrimary])
          }
        }
        .layoutWeight(1)
        .height(38)
        .borderRadius(10)
        .onClick(() => {
          void this.handlePickAndUploadImage();
        })

        // 2. ImageHost cloud gallery / paste image URL
        Stack() {
          SymbolGlyph($r('sys.symbol.arrow_up_icloud'))
            .fontSize(19)
            .fontColor([this.activePanel === 'imagehost' ? this.tokens.brandPrimary : this.tokens.textPrimary])
        }
        .layoutWeight(1)
        .height(38)
        .borderRadius(10)
        .backgroundColor(this.activePanel === 'imagehost' ? this.tokens.brandSoft : Color.Transparent)
        .onClick(() => this.togglePanel('imagehost'))

        // 3. Emoji & NodeSeek Stickers
        Stack() {
          SymbolGlyph($r('sys.symbol.face'))
            .fontSize(19)
            .fontColor([this.activePanel === 'emoji' ? this.tokens.brandPrimary : this.tokens.textPrimary])
        }
        .layoutWeight(1)
        .height(38)
        .borderRadius(10)
        .backgroundColor(this.activePanel === 'emoji' ? this.tokens.brandSoft : Color.Transparent)
        .onClick(() => this.togglePanel('emoji'))

        // 4. @ Mention thread participants
        Stack() {
          SymbolGlyph($r('sys.symbol.at'))
            .fontSize(18)
            .fontColor([this.activePanel === 'mention' ? this.tokens.brandPrimary : this.tokens.textPrimary])
        }
        .layoutWeight(1)
        .height(38)
        .borderRadius(10)
        .backgroundColor(this.activePanel === 'mention' ? this.tokens.brandSoft : Color.Transparent)
        .onClick(() => this.togglePanel('mention'))

        // 5. Bold
        Stack() {
          Text('B')
            .fontSize(16.5)
            .fontWeight(FontWeight.Bolder)
            .fontColor(this.tokens.textPrimary)
        }
        .layoutWeight(1)
        .height(38)
        .borderRadius(10)
        .onClick(() => this.insertSnippet('**加粗文本**'))

        // 6. Link
        Stack() {
          SymbolGlyph($r('sys.symbol.link'))
            .fontSize(18)
            .fontColor([this.tokens.textPrimary])
        }
        .layoutWeight(1)
        .height(38)
        .borderRadius(10)
        .onClick(() => this.insertSnippet('[链接文字](https://)'))

        // 7. Quote
        Stack() {
          SymbolGlyph($r('sys.symbol.quote'))
            .fontSize(17)
            .fontColor([this.tokens.textPrimary])
        }
        .layoutWeight(1)
        .height(38)
        .borderRadius(10)
        .onClick(() => this.insertSnippet('\n> '))

        // 8. Code block
        Stack() {
          SymbolGlyph($r('sys.symbol.code'))
            .fontSize(18)
            .fontColor([this.tokens.textPrimary])
        }
        .layoutWeight(1)
        .height(38)
        .borderRadius(10)
        .onClick(() => this.insertSnippet('\n```\n\n```\n'))

        // 9. Bullet list
        Stack() {
          SymbolGlyph($r('sys.symbol.list_bullet'))
            .fontSize(18)
            .fontColor([this.tokens.textPrimary])
        }
        .layoutWeight(1)
        .height(38)
        .borderRadius(10)
        .onClick(() => this.insertSnippet('\n- '))
      }
      .width('100%')
      .padding({ left: 6, right: 6, top: 4, bottom: 4 })
      .backgroundColor(this.tokens.bgPage)
      .borderRadius(14)

      // Expandable sub-panels
      if (this.activePanel === 'emoji') {
        this.renderEmojiStickerPanel()
      } else if (this.activePanel === 'mention') {
        this.renderMentionPanel()
      } else if (this.activePanel === 'imagehost') {
        this.renderImageHostPanel()
      }
    }
    .width('100%')
    .padding({
      left: 16,
      right: 16,
      top: 8,
      bottom: Math.max(18, this.safeAreaBottom + 10)
    })
    .backgroundColor(this.tokens.bgCard)
    .borderRadius({ topLeft: 24, topRight: 24 })
    .shadow({ radius: 24, color: this.tokens.shadowColor, offsetX: 0, offsetY: -4 })
  }

  @Builder
  renderEmojiStickerPanel() {
    Column({ space: 8 }) {
      // Tab switcher: Emoji | AC娘 | 洋葱头 | 小黄鸡
      Row({ space: 6 }) {
        this.stickerTabChip('Emoji', 0)
        ForEach(NodeSeekSite.STICKER_GROUPS, (g: StickerGroupDef, idx: number) => {
          this.stickerTabChip(g.label, idx + 1)
        }, (g: StickerGroupDef) => g.id)
      }
      .width('100%')

      if (this.stickerTabIndex === 0) {
        Scroll() {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(NodeSeekSite.UNICODE_EMOJIS, (emoji: string) => {
              Text(emoji)
                .fontSize(22)
                .padding(7)
                .onClick(() => this.insertSnippet(emoji))
            }, (emoji: string) => emoji)
          }
          .width('100%')
        }
        .height(132)
        .width('100%')
      } else {
        Scroll() {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
            ForEach(
              this.buildStickerUrls(NodeSeekSite.STICKER_GROUPS[this.stickerTabIndex - 1]),
              (url: string) => {
                StickerThumbItem({
                  stickerUrl: url,
                  onPick: () => this.insertSnippet(`![](${url})`)
                })
              },
              (url: string) => url
            )
          }
          .width('100%')
        }
        .height(132)
        .width('100%')
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(this.tokens.bgPage)
    .borderRadius(14)
  }

  @Builder
  stickerTabChip(label: string, idx: number) {
    Text(label)
      .fontSize(11.5)
      .fontWeight(this.stickerTabIndex === idx ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.stickerTabIndex === idx ? this.tokens.brandOnSolid : this.tokens.textSecondary)
      .backgroundColor(this.stickerTabIndex === idx ? this.tokens.brandPrimary : this.tokens.bgCard)
      .borderRadius(12)
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .onClick(() => {
        this.stickerTabIndex = idx;
      })
  }

  @Builder
  renderMentionPanel() {
    Column({ space: 8 }) {
      Row() {
        Text('提及本帖成员')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.textSecondary)
        Blank()
        Text('插入 @')
          .fontSize(11.5)
          .fontColor(this.tokens.brandPrimary)
          .onClick(() => this.insertSnippet('@'))
      }
      .width('100%')

      if (this.mentionCandidates.length === 0) {
        Text('当前帖子暂无可快速提及的成员，可直接输入 @用户名')
          .fontSize(12)
          .fontColor(this.tokens.textMuted)
          .padding({ top: 10, bottom: 10 })
      } else {
        Scroll() {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.mentionCandidates, (name: string) => {
              Text(`@${name}`)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tokens.brandPrimary)
                .backgroundColor(this.tokens.bgCard)
                .border({ width: 0.6, color: this.tokens.borderSubtle })
                .borderRadius(14)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .margin({ right: 6, bottom: 6 })
                .onClick(() => {
                  this.insertSnippet(`@${name} `);
                  this.activePanel = 'none';
                })
            }, (name: string) => name)
          }
          .width('100%')
        }
        .constraintSize({ maxHeight: 120 })
        .width('100%')
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(this.tokens.bgPage)
    .borderRadius(14)
  }

  @Builder
  renderImageHostPanel() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        TextInput({ placeholder: '粘贴图片链接 https://...', text: this.manualImageUrl })
          .layoutWeight(1)
          .height(34)
          .fontSize(12.5)
          .fontColor(this.tokens.textPrimary)
          .placeholderColor(this.tokens.textMuted)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(10)
          .padding({ left: 10, right: 10 })
          .onChange((v: string) => {
            this.manualImageUrl = v;
          })

        Button('插入')
          .height(34)
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.brandOnSolid)
          .backgroundColor(this.tokens.brandPrimary)
          .borderRadius(10)
          .onClick(() => {
            const u = this.manualImageUrl.trim();
            if (u.length > 0) {
              this.insertSnippet(`\n![](${u})\n`);
              this.manualImageUrl = '';
              this.activePanel = 'none';
            }
          })
      }
      .width('100%')

      Row() {
        Text('图床已传图片')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.textSecondary)
        Blank()
        if (this.onOpenImageHost) {
          Text('管理图床 ›')
            .fontSize(11.5)
            .fontColor(this.tokens.brandPrimary)
            .onClick(() => {
              this.closeSheet();
              if (this.onOpenImageHost) {
                this.onOpenImageHost();
              }
            })
        }
      }
      .width('100%')

      if (this.loadingHostedImages) {
        Row({ space: 6 }) {
          LoadingProgress().width(16).height(16).color(this.tokens.brandPrimary)
          Text('正在读取图床列表...').fontSize(11.5).fontColor(this.tokens.textMuted)
        }
        .padding({ top: 6, bottom: 6 })
      } else if (this.hostedImages.length === 0) {
        Text('点击左侧相册图标上传图片，或前往「图床」配置 NodeImage / Lsky Pro')
          .fontSize(11.5)
          .fontColor(this.tokens.textMuted)
          .padding({ top: 4, bottom: 4 })
      } else {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.hostedImages, (img: HostedImageItem) => {
              Column({ space: 3 }) {
                Image(img.url)
                  .width(64)
                  .height(64)
                  .borderRadius(10)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(this.tokens.bgCard)
                Text(img.fileName || '图片')
                  .fontSize(9.5)
                  .fontFamily(ThemeManager.MONO_FONT)
                  .fontColor(this.tokens.textMuted)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width(64)
                  .textAlign(TextAlign.Center)
              }
              .onClick(() => {
                this.insertSnippet(`\n![${img.fileName || 'image'}](${img.url})\n`);
                this.activePanel = 'none';
              })
            }, (img: HostedImageItem) => img.id)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }
    }
    .width('100%')
    .padding(10)
    .backgroundColor(this.tokens.bgPage)
    .borderRadius(14)
  }
}
