import promptAction from '@ohos.promptAction';
import { ModelsHelper, PostItem } from '../model/Models';
import { SiteException } from '../model/SiteError';
import { ThemeManager, ThemeTokens } from '../common/Theme';
import { ForumRepository } from '../services/ForumRepository';
import { LocalStoreService } from '../services/LocalStoreService';

/**
 * Persistent trade keyword sniper sheet with real live scanning of NodeSeek's trade board.
 */
@Component
export struct KeywordMonitorSheet {
  @Prop tokens: ThemeTokens;
  @Link keywords: string[];
  @State newKeyword: string = '';
  @State scanning: boolean = false;
  @State scanStatus: string = '';
  @State matchedPosts: PostItem[] = [];

  onOpenPost?: (post: PostItem) => void;
  onClose?: () => void;

  private async addKeyword(): Promise<void> {
    const val = this.newKeyword.trim();
    if (val.length === 0) {
      return;
    }
    if (this.keywords.indexOf(val) < 0) {
      const next = [...this.keywords, val];
      this.keywords = next;
      await LocalStoreService.getInstance().saveMonitorKeywords(next);
      promptAction.showToast({ message: `已保存蹲机词「${val}」` });
    }
    this.newKeyword = '';
  }

  private async removeKeyword(target: string): Promise<void> {
    const next = this.keywords.filter((k: string) => k !== target);
    this.keywords = next;
    await LocalStoreService.getInstance().saveMonitorKeywords(next);
  }

  private async scanTradeBoard(): Promise<void> {
    if (this.scanning) {
      return;
    }
    if (this.keywords.length === 0) {
      promptAction.showToast({ message: '请先添加至少一个蹲机关键词' });
      return;
    }
    this.scanning = true;
    this.scanStatus = '正在实时拉取交易区最新帖子...';
    try {
      const page = await ForumRepository.getInstance().fetchFeedPage('trade', 1, 'postTime');
      const lowerKws: string[] = [];
      for (let i = 0; i < this.keywords.length; i++) {
        lowerKws.push(this.keywords[i].toLowerCase());
      }
      const hits: PostItem[] = [];
      for (let i = 0; i < page.posts.length; i++) {
        const s = page.posts[i];
        const titleLower = s.title.toLowerCase();
        let matched = false;
        for (let k = 0; k < lowerKws.length; k++) {
          if (titleLower.indexOf(lowerKws[k]) >= 0) {
            matched = true;
            break;
          }
        }
        if (matched) {
          hits.push(ModelsHelper.fromPostSummary(s));
        }
      }
      this.matchedPosts = hits;
      this.scanStatus = hits.length > 0
        ? `已扫描交易区最新 ${page.posts.length} 帖，命中 ${hits.length} 条`
        : `已扫描交易区最新 ${page.posts.length} 帖，暂无命中`;
    } catch (e) {
      this.scanStatus = SiteException.toUserMessage(e as Error);
    } finally {
      this.scanning = false;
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
          Text('交易区关键词蹲机')
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          Blank()
          Text('关闭')
            .fontSize(13)
            .fontColor(this.tokens.textMuted)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
        }
        .width('100%')

        // Keyword tags
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.keywords, (kw: string) => {
            Row({ space: 6 }) {
              Text(kw)
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tokens.pastelCyanText)
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(11)
                .fontColor([this.tokens.pastelCyanText])
            }
            .padding({ left: 12, right: 10, top: 6, bottom: 6 })
            .margin({ right: 8, bottom: 8 })
            .backgroundColor(this.tokens.pastelCyanBg)
            .borderRadius(16)
            .onClick(() => {
              void this.removeKeyword(kw);
            })
          }, (kw: string) => `kw_${kw}`)
        }
        .width('100%')

        // Add keyword row
        Row({ space: 8 }) {
          TextInput({ placeholder: '添加关键词，如：大妈、软银、CN2', text: this.newKeyword })
            .layoutWeight(1)
            .height(40)
            .fontSize(13)
            .fontColor(this.tokens.textPrimary)
            .placeholderColor(this.tokens.textMuted)
            .backgroundColor(this.tokens.bgElevated)
            .border({ width: 0.8, color: this.tokens.borderSubtle })
            .borderRadius(14)
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => {
              this.newKeyword = v;
            })
            .onSubmit(() => {
              void this.addKeyword();
            })

          Button('添加')
            .height(40)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.brandOnSolid)
            .backgroundColor(this.tokens.brandPrimary)
            .borderRadius(14)
            .padding({ left: 16, right: 16 })
            .onClick(() => {
              void this.addKeyword();
            })
        }
        .width('100%')

        // Live scan trigger
        Button(this.scanning ? '正在扫描交易区...' : '立即扫描交易区最新帖子')
          .width('100%')
          .height(42)
          .fontSize(13.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.brandOnSolid)
          .backgroundColor(this.tokens.brandPrimary)
          .borderRadius(14)
          .enabled(!this.scanning)
          .onClick(() => {
            void this.scanTradeBoard();
          })

        if (this.scanStatus.length > 0) {
          Text(this.scanStatus)
            .fontSize(11.5)
            .fontColor(this.tokens.textSecondary)
            .width('100%')
        }

        if (this.matchedPosts.length > 0) {
          Scroll() {
            Column({ space: 8 }) {
              ForEach(this.matchedPosts, (p: PostItem) => {
                Column({ space: 4 }) {
                  Text(p.title)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.tokens.textPrimary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Row() {
                    Text(`@${p.author}`)
                      .fontSize(11)
                      .fontColor(this.tokens.textSecondary)
                    Blank()
                    Text(`${p.timeAgo} · ${p.replies}评`)
                      .fontSize(10.5)
                      .fontFamily(ThemeManager.MONO_FONT)
                      .fontColor(this.tokens.textMuted)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(11)
                .backgroundColor(this.tokens.bgElevated)
                .borderRadius(12)
                .onClick(() => {
                  if (this.onClose) {
                    this.onClose();
                  }
                  if (this.onOpenPost) {
                    this.onOpenPost(p);
                  }
                })
              }, (p: PostItem) => `km_${p.postId}`)
            }
            .width('100%')
          }
          .constraintSize({ maxHeight: 240 })
          .scrollBar(BarState.Off)
        }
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
}
