import promptAction from '@ohos.promptAction';
import { DmMessageItem, DmThreadItem } from '../model/Models';
import { SiteException } from '../model/SiteError';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { InboxRepository } from '../services/InboxRepository';

/**
 * Direct Message Chat Page strictly matching `dmChatPane` in `nodeseek_harmony_ui.html`.
 */
@Component
export struct DmChatPage {
  @Prop uid: number = 0;
  @Prop initialThread: DmThreadItem | null = null;
  @Prop tokens: ThemeTokens;
  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;

  @State userName: string = '';
  @State topic: string = '站内担保私信';
  @State messages: DmMessageItem[] = [];
  @State inputText: string = '';
  @State sending: boolean = false;
  @State isLive: boolean = false;

  private readonly inbox: InboxRepository = InboxRepository.getInstance();
  private readonly scroller: Scroller = new Scroller();

  onBack?: () => void;

  aboutToAppear(): void {
    if (this.initialThread) {
      this.userName = this.initialThread.user;
      this.topic = this.initialThread.topic;
      this.messages = [...this.initialThread.messages];
      this.isLive = this.initialThread.isLive;
    } else {
      this.userName = `UID ${this.uid}`;
      this.isLive = this.uid > 0;
    }
    if (this.isLive && this.uid > 0) {
      void this.loadLiveThread();
    }
  }

  private async loadLiveThread(): Promise<void> {
    try {
      const t = await this.inbox.fetchMessageThread(this.uid);
      this.userName = t.userName;
      const mapped: DmMessageItem[] = [];
      for (let i = 0; i < t.messages.length; i++) {
        const m = t.messages[i];
        mapped.push({
          id: m.id,
          fromMe: m.isMine,
          text: m.content,
          time: m.sentAtText || ''
        });
      }
      this.messages = mapped;
      if (t.unreadIds.length > 0) {
        void this.inbox.markMessagesRead(t.unreadIds);
      }
      setTimeout(() => {
        this.scroller.scrollEdge(Edge.Bottom);
      }, 100);
    } catch (_e) {
      // Keep initial preview messages if offline
    }
  }

  private async sendMessage(): Promise<void> {
    const text = this.inputText.trim();
    if (text.length === 0 || this.sending) {
      return;
    }
    if (this.isLive && this.uid > 0) {
      this.sending = true;
      try {
        await this.inbox.sendDirectMessage(this.uid, text, true);
        this.inputText = '';
        await this.loadLiveThread();
      } catch (e) {
        try {
          promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
        } catch (_e) {
          // ignore
        }
      } finally {
        this.sending = false;
      }
      return;
    }

    this.messages = [...this.messages, {
      id: `local_${Date.now()}`,
      fromMe: true,
      text: text,
      time: '刚刚'
    }];
    this.inputText = '';
    setTimeout(() => {
      this.scroller.scrollEdge(Edge.Bottom);
    }, 60);
  }

  build() {
    Column() {
      // Frosted-glass header
      Row({ space: 10 }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(18)
            .fontColor([this.tokens.iconColor])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.tokens.bgCard)
        .onClick(() => {
          if (this.onBack) {
            this.onBack();
          }
        })

        Column({ space: 1 }) {
          Text(`@${this.userName}`)
            .fontSize(14.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Text(`关于：${this.topic}`)
            .fontSize(10.5)
            .fontColor(this.tokens.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('站内担保')
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.pastelMistText)
          .backgroundColor(this.tokens.pastelMistBg)
          .borderRadius(12)
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.safeAreaTop + 8, bottom: 10 })
      .backgroundColor(this.tokens.glassBg)
      .backgroundBlurStyle(BlurStyle.Thin)
      .border({ width: { bottom: 0.6 }, color: this.tokens.borderSubtle })

      // Bubbles
      List({ space: 10, scroller: this.scroller }) {
        ForEach(this.messages, (m: DmMessageItem) => {
          ListItem() {
            Row() {
              if (m.fromMe) {
                Blank()
              }
              Column({ space: 4 }) {
                Text(m.text)
                  .fontSize(13)
                  .fontColor(m.fromMe ? this.tokens.brandOnSolid : this.tokens.textPrimary)
                  .lineHeight(20)
                Text(m.time)
                  .fontSize(9.5)
                  .fontFamily(ThemeManager.MONO_FONT)
                  .fontColor(m.fromMe ? this.tokens.brandOnSolid : this.tokens.textMuted)
                  .opacity(0.75)
                  .alignSelf(ItemAlign.End)
              }
              .constraintSize({ maxWidth: '78%' })
              .padding({ left: 14, right: 14, top: 10, bottom: 8 })
              .backgroundColor(m.fromMe ? this.tokens.brandPrimary : this.tokens.bgCard)
              .borderRadius({
                topLeft: 18,
                topRight: 18,
                bottomLeft: m.fromMe ? 18 : 4,
                bottomRight: m.fromMe ? 4 : 18
              })
              .shadow({ radius: 10, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
              if (!m.fromMe) {
                Blank()
              }
            }
            .width('100%')
          }
        }, (m: DmMessageItem) => m.id)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .layoutWeight(1)

      // Frosted-glass bottom input
      Row({ space: 8 }) {
        TextInput({ placeholder: '输入私信内容...', text: this.inputText })
          .layoutWeight(1)
          .height(38)
          .fontSize(13)
          .fontColor(this.tokens.textPrimary)
          .placeholderColor(this.tokens.textMuted)
          .backgroundColor(this.tokens.bgCard)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
          .borderRadius(19)
          .padding({ left: 14, right: 14 })
          .enterKeyType(EnterKeyType.Send)
          .onChange((v: string) => {
            this.inputText = v;
          })
          .onSubmit(() => {
            void this.sendMessage();
          })

        Button(this.sending ? '...' : '发送')
          .height(36)
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.brandOnSolid)
          .backgroundColor(this.tokens.brandPrimary)
          .borderRadius(18)
          .padding({ left: 16, right: 16 })
          .enabled(!this.sending)
          .onClick(() => {
            void this.sendMessage();
          })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 8, bottom: this.safeAreaBottom + 8 })
      .backgroundColor(this.tokens.glassBg)
      .backgroundBlurStyle(BlurStyle.Thin)
      .border({ width: { top: 0.6 }, color: this.tokens.borderSubtle })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.tokens.bgPage)
  }
}
