import pasteboard from '@ohos.pasteboard';
import promptAction from '@ohos.promptAction';
import { DirectMessage, MessageThread } from '../model/ForumModels';
import { SiteException } from '../model/SiteError';
import { AppPalette } from '../theme/AppTheme';
import { InboxRepository } from '../services/InboxRepository';
import { MarkdownParser } from '../core/MarkdownParser';
import { RichContentView } from '../components/RichContentView';
import { StatusView } from '../components/StatusView';

@Component
export struct MessageThreadPage {
  @Prop uid: number = 0;
  @Prop initialUserName: string = '';
  @Prop palette: AppPalette;
  @Prop fontScale: number = 1.0;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;

  @State thread: MessageThread | null = null;
  @State isLoading: boolean = true;
  @State errorMessage: string = '';
  @State draftText: string = '';
  @State useMarkdown: boolean = true;
  @State sending: boolean = false;

  private readonly inbox: InboxRepository = InboxRepository.getInstance();
  private readonly scroller: Scroller = new Scroller();

  onBack?: () => void;
  onOpenUser?: (uid: number, name: string) => void;

  aboutToAppear(): void {
    void this.loadThread();
  }

  private async loadThread(): Promise<void> {
    this.isLoading = true;
    this.errorMessage = '';
    try {
      const data = await this.inbox.fetchMessageThread(this.uid);
      this.thread = data;
      if (data.unreadIds.length > 0) {
        void this.inbox.markMessagesRead(data.unreadIds);
      }
      setTimeout(() => {
        this.scroller.scrollEdge(Edge.Bottom);
      }, 100);
    } catch (e) {
      this.errorMessage = SiteException.toUserMessage(e as Error);
    } finally {
      this.isLoading = false;
    }
  }

  private async handleSend(): Promise<void> {
    const text = this.draftText.trim();
    if (text.length === 0 || this.sending) {
      return;
    }
    this.sending = true;
    try {
      await this.inbox.sendDirectMessage(this.uid, text, this.useMarkdown);
      this.draftText = '';
      await this.loadThread();
    } catch (e) {
      promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
    } finally {
      this.sending = false;
    }
  }

  private quoteMessage(msg: DirectMessage): void {
    const quoted = msg.content
      .split('\n')
      .map((line: string) => `> ${line}`)
      .join('\n');
    this.draftText = `${quoted}\n\n${this.draftText}`;
    promptAction.showToast({ message: '已引用至输入框' });
  }

  private copyMessage(msg: DirectMessage): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, msg.content);
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制消息内容' });
    } catch (_e) {
      // ignore
    }
  }

  build() {
    Column() {
      // Header
      Row({ space: 10 }) {
        Text('←')
          .fontSize(20)
          .fontColor(this.palette.textPrimary)
          .padding({ left: 4, right: 8, top: 4, bottom: 4 })
          .onClick(() => {
            if (this.onBack) {
              this.onBack();
            }
          })

        Column({ space: 1 }) {
          Text(this.thread?.userName || this.initialUserName || `UID ${this.uid}`)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette.textPrimary)
          if (this.thread && this.thread.level > 0) {
            Text(`Lv${this.thread.level}`)
              .fontSize(11)
              .fontColor(this.palette.textMuted)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        .onClick(() => {
          if (this.onOpenUser && this.thread && this.thread.userName !== '系统通知') {
            this.onOpenUser(this.uid, this.thread.userName);
          }
        })

        Text('刷新')
          .fontSize(13)
          .fontColor(this.palette.accent)
          .onClick(() => {
            void this.loadThread();
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.safeAreaTop + 10, bottom: 10 })
      .backgroundColor(this.palette.surface)
      .border({ width: { bottom: 0.5 }, color: this.palette.divider })

      // Messages list
      if (this.isLoading && !this.thread) {
        StatusView({ title: '正在加载会话...', isLoading: true, palette: this.palette })
          .layoutWeight(1)
      } else if (this.errorMessage.length > 0 && !this.thread) {
        StatusView({
          title: this.errorMessage,
          primaryActionLabel: '重试',
          palette: this.palette,
          onPrimaryAction: () => {
            void this.loadThread();
          }
        })
          .layoutWeight(1)
      } else if (this.thread) {
        List({ space: 12, scroller: this.scroller }) {
          ForEach(this.thread.messages, (msg: DirectMessage) => {
            ListItem() {
              Column({ space: 4 }) {
                Column({ space: 6 }) {
                  if (msg.isMarkdown) {
                    RichContentView({
                      nodes: MarkdownParser.parse(msg.content),
                      palette: this.palette,
                      fontScale: this.fontScale,
                      compact: true
                    })
                  } else {
                    Text(msg.content)
                      .fontSize(14.5 * this.fontScale)
                      .fontColor(this.palette.textPrimary)
                      .lineHeight(21 * this.fontScale)
                  }

                  Row({ space: 12 }) {
                    Text(msg.sentAtText)
                      .fontSize(11)
                      .fontColor(this.palette.textMuted)
                    Text('复制')
                      .fontSize(11)
                      .fontColor(this.palette.accent)
                      .onClick(() => this.copyMessage(msg))
                    Text('引用')
                      .fontSize(11)
                      .fontColor(this.palette.accent)
                      .onClick(() => this.quoteMessage(msg))
                  }
                }
                .constraintSize({ maxWidth: '84%' })
                .padding(12)
                .backgroundColor(msg.isMine ? this.palette.accentSoft : this.palette.surface)
                .borderRadius(16)
                .border({ width: 0.6, color: msg.isMine ? this.palette.accent : this.palette.border })
              }
              .width('100%')
              .alignItems(msg.isMine ? HorizontalAlign.End : HorizontalAlign.Start)
            }
          }, (msg: DirectMessage) => `dm_msg_${msg.id}`)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12, bottom: 14 })
        .layoutWeight(1)
      }

      // Composer bar (hidden for 系统通知)
      if (!this.thread || this.thread.userName !== '系统通知') {
        Row({ space: 8 }) {
          Text(this.useMarkdown ? 'MD' : 'TXT')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.useMarkdown ? this.palette.accentText : this.palette.textMuted)
            .backgroundColor(this.useMarkdown ? this.palette.accentSoft : this.palette.surfaceMuted)
            .borderRadius(10)
            .padding({ left: 8, right: 8, top: 7, bottom: 7 })
            .onClick(() => {
              this.useMarkdown = !this.useMarkdown;
            })

          TextInput({ placeholder: '输入私信内容...', text: this.draftText })
            .layoutWeight(1)
            .height(38)
            .fontSize(14)
            .fontColor(this.palette.textPrimary)
            .placeholderColor(this.palette.textMuted)
            .backgroundColor(this.palette.surfaceElevated)
            .borderRadius(19)
            .padding({ left: 14, right: 14 })
            .onChange((val: string) => {
              this.draftText = val;
            })

          Button(this.sending ? '...' : '发送')
            .height(36)
            .fontSize(13.5)
            .fontColor(this.palette.accentOnSolid)
            .backgroundColor(this.draftText.trim().length > 0 ? this.palette.accent : this.palette.surfaceMuted)
            .borderRadius(18)
            .enabled(this.draftText.trim().length > 0 && !this.sending)
            .onClick(() => {
              void this.handleSend();
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: this.safeAreaBottom + 8 })
        .backgroundColor(this.palette.surface)
        .border({ width: { top: 0.5 }, color: this.palette.divider })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvas)
  }
}
