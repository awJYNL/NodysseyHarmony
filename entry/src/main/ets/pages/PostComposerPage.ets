import promptAction from '@ohos.promptAction';
import { Board } from '../model/ForumModels';
import { NodeSeekSite } from '../model/SiteConfig';
import { SiteException } from '../model/SiteError';
import { AppPalette } from '../theme/AppTheme';
import { ForumRepository } from '../services/ForumRepository';
import { LocalStoreService } from '../services/LocalStoreService';
import { MarkdownParser } from '../core/MarkdownParser';
import { RichContentView } from '../components/RichContentView';

export interface PermissionOption {
  rank: number;
  label: string;
}

@Component
export struct PostComposerPage {
  @Prop initialBoardSlug: string = '';
  @Prop editPostId: number = 0;
  @Prop editTitle: string = '';
  @Prop editBody: string = '';
  @Prop editRank: number = 0;
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;
  @StorageProp('selfRank') selfRank: number = 1;

  @State boards: Board[] = [];
  @State selectedBoardSlug: string = 'daily';
  @State selectedBoardTitle: string = '日常';
  @State permissionRank: number = 0;
  @State titleText: string = '';
  @State bodyText: string = '';
  @State showPreview: boolean = false;
  @State showEmojis: boolean = false;
  @State publishing: boolean = false;

  private readonly repo: ForumRepository = ForumRepository.getInstance();
  private readonly store: LocalStoreService = LocalStoreService.getInstance();

  onBack?: () => void;
  onPublished?: (postId: number) => void;

  aboutToAppear(): void {
    void this.initComposer();
  }

  private async initComposer(): Promise<void> {
    const allBoards = await this.repo.getBoards(false);
    const selectable: Board[] = [];
    for (let i = 0; i < allBoards.length; i++) {
      if (allBoards[i].slug.length > 0 && !allBoards[i].adminOnly) {
        selectable.push(allBoards[i]);
      }
    }
    this.boards = selectable;

    if (this.editPostId > 0) {
      this.titleText = this.editTitle;
      this.bodyText = this.editBody;
      this.permissionRank = this.editRank;
      return;
    }

    const draft = await this.store.getPostDraft();
    if (draft && (draft.title.length > 0 || draft.body.length > 0)) {
      this.titleText = draft.title;
      this.bodyText = draft.body;
      this.permissionRank = draft.permissionRank;
      if (draft.boardSlug.length > 0) {
        this.selectedBoardSlug = draft.boardSlug;
        this.selectedBoardTitle = draft.boardTitle || draft.boardSlug;
      }
    } else if (this.initialBoardSlug.length > 0) {
      this.selectBoardBySlug(this.initialBoardSlug);
    } else if (selectable.length > 0) {
      this.selectedBoardSlug = selectable[0].slug;
      this.selectedBoardTitle = selectable[0].title;
    }
  }

  private selectBoardBySlug(slug: string): void {
    for (let i = 0; i < this.boards.length; i++) {
      if (this.boards[i].slug === slug) {
        this.selectedBoardSlug = this.boards[i].slug;
        this.selectedBoardTitle = this.boards[i].title;
        return;
      }
    }
  }

  private permissionOptions(): PermissionOption[] {
    const opts: PermissionOption[] = [{ rank: 0, label: '公开' }];
    const maxLv = Math.max(1, Math.min(6, this.selfRank > 0 ? this.selfRank : 1));
    for (let lv = 1; lv <= maxLv; lv++) {
      opts.push({ rank: lv, label: `Lv${lv}` });
    }
    opts.push({ rank: 255, label: '私有' });
    return opts;
  }

  private persistDraft(): void {
    if (this.editPostId > 0) {
      return;
    }
    void this.store.savePostDraft({
      title: this.titleText,
      body: this.bodyText,
      boardSlug: this.selectedBoardSlug,
      boardTitle: this.selectedBoardTitle,
      permissionRank: this.permissionRank,
      savedAt: Date.now()
    });
  }

  private insertText(snippet: string): void {
    this.bodyText = `${this.bodyText}${snippet}`;
    this.persistDraft();
  }

  private async submit(): Promise<void> {
    if (this.publishing) {
      return;
    }
    if (this.titleText.trim().length === 0) {
      promptAction.showToast({ message: '请输入帖子标题' });
      return;
    }
    if (this.bodyText.trim().length === 0) {
      promptAction.showToast({ message: '请输入帖子正文' });
      return;
    }
    this.publishing = true;
    try {
      if (this.editPostId > 0) {
        await this.repo.editDiscussion(this.editPostId, this.titleText, this.bodyText, this.permissionRank);
        promptAction.showToast({ message: '帖子已更新' });
        if (this.onPublished) {
          this.onPublished(this.editPostId);
        }
      } else {
        const newId = await this.repo.publishDiscussion(
          this.titleText,
          this.bodyText,
          this.selectedBoardSlug,
          this.permissionRank
        );
        await this.store.clearPostDraft();
        promptAction.showToast({ message: '发帖成功' });
        if (this.onPublished) {
          this.onPublished(newId);
        }
      }
    } catch (e) {
      promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
    } finally {
      this.publishing = false;
    }
  }

  build() {
    Column() {
      // Top bar
      Row({ space: 10 }) {
        Text('←')
          .fontSize(20)
          .fontColor(this.palette.textPrimary)
          .padding({ left: 4, right: 8, top: 4, bottom: 4 })
          .onClick(() => {
            this.persistDraft();
            if (this.onBack) {
              this.onBack();
            }
          })

        Text(this.editPostId > 0 ? '编辑主题' : '发布新主题')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .layoutWeight(1)

        Text(this.showPreview ? '返回编辑' : '预览')
          .fontSize(14)
          .fontColor(this.palette.accent)
          .padding({ left: 8, right: 8 })
          .onClick(() => {
            this.showPreview = !this.showPreview;
          })

        Button(this.publishing ? '提交中' : (this.editPostId > 0 ? '保存' : '发布'))
          .height(34)
          .fontSize(13.5)
          .fontColor(this.palette.accentOnSolid)
          .backgroundColor(this.palette.accent)
          .borderRadius(17)
          .padding({ left: 16, right: 16 })
          .enabled(!this.publishing)
          .onClick(() => {
            void this.submit();
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.surface)
      .border({ width: { bottom: 0.5 }, color: this.palette.divider })

      Scroll() {
        Column({ space: 14 }) {
          // Board selector (only when creating a new discussion)
          if (this.editPostId === 0) {
            Column({ space: 8 }) {
              Text('选择版块')
                .fontSize(12.5)
                .fontColor(this.palette.textSecondary)
              Scroll() {
                Row({ space: 8 }) {
                  ForEach(this.boards, (b: Board) => {
                    Text(b.title)
                      .fontSize(13)
                      .fontColor(
                        this.selectedBoardSlug === b.slug ? this.palette.accentOnSolid : this.palette.textSecondary
                      )
                      .backgroundColor(
                        this.selectedBoardSlug === b.slug ? this.palette.accent : this.palette.surface
                      )
                      .border({
                        width: 0.6,
                        color: this.selectedBoardSlug === b.slug ? this.palette.accent : this.palette.border
                      })
                      .borderRadius(14)
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                      .onClick(() => {
                        this.selectedBoardSlug = b.slug;
                        this.selectedBoardTitle = b.title;
                        this.persistDraft();
                      })
                  }, (b: Board) => `cb_${b.slug}`)
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }

          // Reading permission selector
          Column({ space: 8 }) {
            Text('阅读权限')
              .fontSize(12.5)
              .fontColor(this.palette.textSecondary)
            Scroll() {
              Row({ space: 8 }) {
                ForEach(this.permissionOptions(), (opt: PermissionOption) => {
                  Text(opt.label)
                    .fontSize(12.5)
                    .fontColor(
                      this.permissionRank === opt.rank ? this.palette.accentText : this.palette.textSecondary
                    )
                    .backgroundColor(
                      this.permissionRank === opt.rank ? this.palette.accentSoft : this.palette.surface
                    )
                    .border({
                      width: 0.6,
                      color: this.permissionRank === opt.rank ? this.palette.accent : this.palette.border
                    })
                    .borderRadius(12)
                    .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                    .onClick(() => {
                      this.permissionRank = opt.rank;
                      this.persistDraft();
                    })
                }, (opt: PermissionOption) => `perm_${opt.rank}`)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          // Title input
          TextInput({ placeholder: '输入主题标题...', text: this.titleText })
            .width('100%')
            .height(46)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.textPrimary)
            .placeholderColor(this.palette.textMuted)
            .backgroundColor(this.palette.surface)
            .borderRadius(14)
            .padding({ left: 14, right: 14 })
            .onChange((val: string) => {
              this.titleText = val;
              this.persistDraft();
            })

          // Body or Live Preview
          if (this.showPreview) {
            Column({ space: 10 }) {
              Text(this.titleText || '（无标题）')
                .fontSize(18 * this.fontScale)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette.textPrimary)
                .width('100%')
              Divider().color(this.palette.divider)
              RichContentView({
                nodes: MarkdownParser.parse(this.bodyText || '（暂无正文）'),
                palette: this.palette,
                fontScale: this.fontScale
              })
            }
            .width('100%')
            .constraintSize({ minHeight: 260 })
            .padding(16)
            .backgroundColor(this.palette.surface)
            .borderRadius(16)
            .alignItems(HorizontalAlign.Start)
          } else {
            TextArea({ placeholder: '正文内容（支持 Markdown 语法）...', text: this.bodyText })
              .width('100%')
              .height(280)
              .fontSize(15)
              .fontColor(this.palette.textPrimary)
              .placeholderColor(this.palette.textMuted)
              .backgroundColor(this.palette.surface)
              .borderRadius(16)
              .padding(14)
              .onChange((val: string) => {
                this.bodyText = val;
                this.persistDraft();
              })
          }
        }
        .padding({ left: 16, right: 16, top: 14, bottom: 20 })
      }
      .layoutWeight(1)
      .width('100%')

      // Markdown helper bar
      Column({ space: 8 }) {
        Scroll() {
          Row({ space: 8 }) {
            this.mdChip('标题', '\n## ')
            this.mdChip('加粗', '**文字**')
            this.mdChip('代码块', '\n```\n\n```\n')
            this.mdChip('引用', '\n> ')
            this.mdChip('折叠', '\n<details><summary>展开</summary>\n\n</details>\n')
            this.mdChip('链接', '[名称](https://)')
            this.mdChip('图片', '![](https://)')
            Text(this.showEmojis ? '收起表情' : '😀 表情')
              .fontSize(12.5)
              .fontColor(this.showEmojis ? this.palette.accentOnSolid : this.palette.textSecondary)
              .backgroundColor(this.showEmojis ? this.palette.accent : this.palette.surfaceMuted)
              .borderRadius(12)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .onClick(() => {
                this.showEmojis = !this.showEmojis;
              })
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')

        if (this.showEmojis) {
          Scroll() {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(NodeSeekSite.UNICODE_EMOJIS, (emoji: string) => {
                Text(emoji)
                  .fontSize(22)
                  .padding(6)
                  .onClick(() => this.insertText(emoji))
              }, (emoji: string) => emoji)
            }
            .width('100%')
          }
          .height(100)
          .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 8, bottom: this.safeAreaBottom + 8 })
      .backgroundColor(this.palette.surface)
      .border({ width: { top: 0.5 }, color: this.palette.divider })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }

  @Builder
  mdChip(label: string, snippet: string) {
    Text(label)
      .fontSize(12.5)
      .fontColor(this.palette.textSecondary)
      .backgroundColor(this.palette.surfaceMuted)
      .borderRadius(12)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .onClick(() => this.insertText(snippet))
  }
}
