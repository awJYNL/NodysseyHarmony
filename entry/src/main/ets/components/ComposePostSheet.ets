import promptAction from '@ohos.promptAction';
import { PostDraft } from '../model/ForumModels';
import { CategoryFilterItem, ModelsHelper, PostItem } from '../model/Models';
import { SiteException } from '../model/SiteError';
import { ThemeTokens } from '../common/Theme';
import { ForumRepository } from '../services/ForumRepository';
import { LocalStoreService } from '../services/LocalStoreService';
import { SessionService } from '../services/SessionService';
import { ImageHostService } from '../services/ImageHostService';

const COMPOSE_CATS: CategoryFilterItem[] = [
  { title: '日常', slug: 'daily' },
  { title: '技术', slug: 'tech' },
  { title: '交易', slug: 'trade' },
  { title: '测评', slug: 'review' },
  { title: '情报', slug: 'info' }
];

/**
 * Bottom drawer modal for publishing a real NodeSeek thread with persistent draft support.
 */
@Component
export struct ComposePostSheet {
  @Prop tokens: ThemeTokens;
  @Prop currentAuthor: string = '';
  @State selectedSlug: string = 'daily';
  @State selectedTitle: string = '日常';
  @State postTitle: string = '';
  @State postBody: string = '';
  @State permissionRank: number = 0;
  @State publishing: boolean = false;
  @State uploadingImage: boolean = false;
  @State hasLoadedDraft: boolean = false;

  onClose?: () => void;
  onRequireSignIn?: () => void;
  onOpenImageHost?: () => void;
  onDraftChanged?: () => void;
  onPublished?: (newPost: PostItem, remotePostId: number) => void;

  aboutToAppear(): void {
    void this.restoreDraft();
  }

  private async restoreDraft(): Promise<void> {
    const draft = await LocalStoreService.getInstance().getPostDraft();
    if (!draft) {
      return;
    }
    if (draft.title.length > 0 || draft.body.length > 0) {
      this.postTitle = draft.title;
      this.postBody = draft.body;
      this.permissionRank = draft.permissionRank;
      for (let i = 0; i < COMPOSE_CATS.length; i++) {
        if (COMPOSE_CATS[i].slug === draft.boardSlug) {
          this.selectedSlug = COMPOSE_CATS[i].slug;
          this.selectedTitle = COMPOSE_CATS[i].title;
          break;
        }
      }
      this.hasLoadedDraft = true;
    }
  }

  private async saveDraft(silent: boolean = false): Promise<void> {
    const t = this.postTitle.trim();
    const b = this.postBody.trim();
    if (t.length === 0 && b.length === 0) {
      await LocalStoreService.getInstance().clearPostDraft();
      if (this.onDraftChanged) {
        this.onDraftChanged();
      }
      if (!silent) {
        promptAction.showToast({ message: '内容为空，未保存草稿' });
      }
      return;
    }
    const draft: PostDraft = {
      title: this.postTitle,
      body: this.postBody,
      boardSlug: this.selectedSlug,
      boardTitle: this.selectedTitle,
      permissionRank: this.permissionRank,
      savedAt: Date.now()
    };
    await LocalStoreService.getInstance().savePostDraft(draft);
    if (this.onDraftChanged) {
      this.onDraftChanged();
    }
    if (!silent) {
      promptAction.showToast({ message: '已保存到草稿箱' });
      if (this.onClose) {
        this.onClose();
      }
    }
  }

  private async handleInsertImage(): Promise<void> {
    if (this.uploadingImage) {
      return;
    }
    const imgService = ImageHostService.getInstance();
    await imgService.ensureInitialized();
    if (!imgService.isConfigured()) {
      await this.saveDraft(true);
      promptAction.showToast({ message: '请先在图床页连接图床，草稿已自动保存' });
      if (this.onOpenImageHost) {
        this.onOpenImageHost();
      }
      return;
    }
    this.uploadingImage = true;
    try {
      const item = await imgService.pickAndUploadImage();
      if (item) {
        const md = `![${item.fileName || 'image'}](${item.url})`;
        this.postBody = this.postBody.length > 0 ? `${this.postBody}\n${md}\n` : `${md}\n`;
        promptAction.showToast({ message: '图片已上传并插入正文' });
      }
    } catch (e) {
      promptAction.showToast({ message: (e as Error).message || '图片上传失败' });
    } finally {
      this.uploadingImage = false;
    }
  }

  private async handlePublish(): Promise<void> {
    const t = this.postTitle.trim();
    const b = this.postBody.trim();
    if (t.length === 0) {
      promptAction.showToast({ message: '请先输入帖子标题' });
      return;
    }
    if (this.publishing) {
      return;
    }
    if (!SessionService.getInstance().isSignedIn()) {
      await this.saveDraft(true);
      promptAction.showToast({ message: '发帖需要先登录，内容已暂存草稿箱' });
      if (this.onClose) {
        this.onClose();
      }
      if (this.onRequireSignIn) {
        this.onRequireSignIn();
      }
      return;
    }

    this.publishing = true;
    try {
      const remoteId = await ForumRepository.getInstance().publishDiscussion(
        t,
        b.length > 0 ? b : t,
        this.selectedSlug,
        this.permissionRank
      );
      await LocalStoreService.getInstance().clearPostDraft();
      if (this.onDraftChanged) {
        this.onDraftChanged();
      }

      const authorName = this.currentAuthor || '我';
      const created: PostItem = {
        id: String(remoteId),
        postId: remoteId,
        title: t,
        category: this.selectedTitle,
        categorySlug: this.selectedSlug,
        author: authorName,
        authorUid: 0,
        avatarUrl: '',
        avatarColor: ModelsHelper.pickAvatarColor(authorName),
        level: 1,
        timeAgo: '刚刚',
        replies: 0,
        views: 1,
        summary: b.slice(0, 60),
        content: b.length > 0 ? b : t,
        codeSnippet: '',
        isPinned: false,
        isAwarded: false,
        isLocked: false,
        lockLevel: this.permissionRank,
        isRead: false,
        newReplyCount: 0,
        isLive: true,
        comments: []
      };

      promptAction.showToast({ message: '新帖已发布到 NodeSeek 广场' });
      if (this.onPublished) {
        this.onPublished(created, remoteId);
      }
    } catch (e) {
      promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
    } finally {
      this.publishing = false;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#7A0C181C')
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
        })

      Column({ space: 12 }) {
        Row() {
          Text(this.hasLoadedDraft ? '发布新帖 · 已恢复草稿' : '发布新帖')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Blank()
          Text('存草稿')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.tokens.brandPrimary)
            .padding({ left: 8, right: 12, top: 4, bottom: 4 })
            .onClick(() => {
              void this.saveDraft(false);
            })
          Text('取消')
            .fontSize(13)
            .fontColor(this.tokens.textMuted)
            .padding({ left: 4, right: 4, top: 4, bottom: 4 })
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
        }
        .width('100%')

        // Category pills
        Row({ space: 8 }) {
          ForEach(COMPOSE_CATS, (c: CategoryFilterItem) => {
            Text(c.title)
              .fontSize(12)
              .fontWeight(this.selectedSlug === c.slug ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedSlug === c.slug ? this.tokens.brandOnSolid : this.tokens.textSecondary)
              .backgroundColor(this.selectedSlug === c.slug ? this.tokens.brandPrimary : this.tokens.bgElevated)
              .borderRadius(14)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .onClick(() => {
                this.selectedSlug = c.slug;
                this.selectedTitle = c.title;
              })
          }, (c: CategoryFilterItem) => `cc_${c.slug}`)
        }
        .width('100%')

        TextInput({ placeholder: '输入帖子标题（交易帖可加 [出] 或 [收]）', text: this.postTitle })
          .width('100%')
          .height(44)
          .fontSize(13.5)
          .fontColor(this.tokens.textPrimary)
          .placeholderColor(this.tokens.textMuted)
          .backgroundColor(this.tokens.bgElevated)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
          .borderRadius(16)
          .padding({ left: 14, right: 14 })
          .onChange((v: string) => {
            this.postTitle = v;
          })

        TextArea({ placeholder: '分享你的 VPS 测评、折腾经验或交易信息（支持 Markdown）...', text: this.postBody })
          .width('100%')
          .height(128)
          .fontSize(13.5)
          .fontColor(this.tokens.textPrimary)
          .placeholderColor(this.tokens.textMuted)
          .backgroundColor(this.tokens.bgElevated)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
          .borderRadius(16)
          .padding(12)
          .onChange((v: string) => {
            this.postBody = v;
          })

        // Permission & Image Upload row
        Row({ space: 8 }) {
          Text('权限')
            .fontSize(12)
            .fontColor(this.tokens.textSecondary)
          this.permPill('公开', 0)
          this.permPill('Lv1+', 1)
          this.permPill('私有', 255)
          Blank()
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.arrow_up_icloud'))
              .fontSize(13)
              .fontColor([this.tokens.brandPrimary])
            Text(this.uploadingImage ? '上传中...' : '插图')
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.brandPrimary)
          }
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .backgroundColor(this.tokens.brandSoft)
          .borderRadius(12)
          .onClick(() => {
            void this.handleInsertImage();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Button(this.publishing ? '正在发布...' : '立即发布到广场')
          .width('100%')
          .height(44)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.brandOnSolid)
          .backgroundColor(this.tokens.brandPrimary)
          .borderRadius(16)
          .enabled(!this.publishing)
          .onClick(() => {
            void this.handlePublish();
          })
      }
      .width('100%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 18, right: 18, top: 18, bottom: 28 })
      .backgroundColor(this.tokens.bgCard)
      .borderRadius({ topLeft: 26, topRight: 26 })
      .border({ width: 0.8, color: this.tokens.borderSubtle })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  permPill(label: string, rank: number) {
    Text(label)
      .fontSize(11.5)
      .fontWeight(this.permissionRank === rank ? FontWeight.Bold : FontWeight.Regular)
      .fontColor(this.permissionRank === rank ? this.tokens.pastelCyanText : this.tokens.textSecondary)
      .backgroundColor(this.permissionRank === rank ? this.tokens.pastelCyanBg : this.tokens.bgElevated)
      .borderRadius(10)
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .onClick(() => {
        this.permissionRank = rank;
      })
  }
}
