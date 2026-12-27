import promptAction from '@ohos.promptAction';
import pasteboard from '@ohos.pasteboard';
import { LIGHT_TOKENS, ThemeManager, ThemeTokens } from '../common/Theme';
import { SiteException } from '../model/SiteError';
import {
  InviteCodeItem,
  InvitePricing,
  ProfileRepository
} from '../services/ProfileRepository';

/**
 * Native NodeSeek Invite Code page backed by `/api/invite/config`, `/api/invite/list`, and `/api/invite/buyOne`.
 */
@Component
export struct InvitePage {
  @Prop tokens: ThemeTokens = LIGHT_TOKENS;
  onBack: () => void = () => {};

  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;

  private readonly repo: ProfileRepository = ProfileRepository.getInstance();

  @State loading: boolean = false;
  @State buying: boolean = false;
  @State errorMsg: string = '';
  @State pricing: InvitePricing = { coin: null, stardust: null };
  @State codes: InviteCodeItem[] = [];
  @State total: number = 0;
  @State confirmCurrency: '' | 'coin' | 'stardust' = '';

  aboutToAppear(): void {
    void this.loadAll();
  }

  private async loadAll(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      const results = await Promise.all([
        this.repo.fetchInvitePricing(),
        this.repo.fetchInviteCodes(1)
      ]);
      this.pricing = results[0];
      this.codes = results[1].codes;
      this.total = results[1].total;
    } catch (e) {
      this.errorMsg = SiteException.toUserMessage(e as Error);
    } finally {
      this.loading = false;
    }
  }

  private async executeBuy(currency: 'coin' | 'stardust'): Promise<void> {
    if (this.buying) {
      return;
    }
    this.confirmCurrency = '';
    this.buying = true;
    try {
      const res = await this.repo.buyInviteCode(currency);
      promptAction.showToast({ message: res.message });
      if (res.success) {
        await this.loadAll();
      }
    } catch (e) {
      promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
    } finally {
      this.buying = false;
    }
  }

  private copyCode(code: string): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, code);
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制邀请码' });
    } catch (_e) {
      promptAction.showToast({ message: '复制失败' });
    }
  }

  build() {
    Stack() {
      Column() {
        // Top bar
        Row() {
          Row({ space: 8 }) {
            Stack() {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(20)
                .fontColor([this.tokens.textPrimary])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.tokens.bgCard)
            .onClick(() => this.onBack())

            Text('社区邀请码')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.textPrimary)
          }

          Blank()

          Stack() {
            SymbolGlyph($r('sys.symbol.arrow_2_circlepath'))
              .fontSize(18)
              .fontColor([this.tokens.textPrimary])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.tokens.bgCard)
          .onClick(() => {
            void this.loadAll();
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.safeAreaTop + 8, bottom: 10 })

        Scroll() {
          Column({ space: 12 }) {
            if (this.errorMsg.length > 0) {
              Column({ space: 10 }) {
                Text(this.errorMsg)
                  .fontSize(13)
                  .fontColor(this.tokens.badgeCoral)
                  .textAlign(TextAlign.Center)
                Button('重试')
                  .height(36)
                  .padding({ left: 22, right: 22 })
                  .fontSize(13)
                  .fontColor(this.tokens.brandOnSolid)
                  .backgroundColor(this.tokens.brandPrimary)
                  .borderRadius(18)
                  .onClick(() => {
                    void this.loadAll();
                  })
              }
              .width('100%')
              .padding(24)
              .backgroundColor(this.tokens.bgCard)
              .borderRadius(ThemeManager.CARD_RADIUS_LG)
              .alignItems(HorizontalAlign.Center)
            } else {
              // Pricing & Exchange card
              Column({ space: 12 }) {
                Text('兑换新邀请码')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tokens.textPrimary)
                  .width('100%')

                Text('价格直接从 NodeSeek 实时拉取，兑换前需二次确认，避免误扣鸡腿或星辰。')
                  .fontSize(11.5)
                  .lineHeight(17)
                  .fontColor(this.tokens.textSecondary)
                  .width('100%')

                if (this.loading && this.pricing.coin === null && this.pricing.stardust === null) {
                  Row({ space: 8 }) {
                    LoadingProgress().width(18).height(18).color(this.tokens.brandPrimary)
                    Text('正在读取实时兑换价格...').fontSize(12).fontColor(this.tokens.textSecondary)
                  }
                  .width('100%')
                } else {
                  Row({ space: 10 }) {
                    if (this.pricing.coin !== null) {
                      Column({ space: 8 }) {
                        Text('鸡腿兑换')
                          .fontSize(11.5)
                          .fontColor(this.tokens.pastelLavenderText)
                        Text(`${this.pricing.coin.cost} 鸡腿`)
                          .fontSize(18)
                          .fontWeight(FontWeight.Bold)
                          .fontFamily(ThemeManager.MONO_FONT)
                          .fontColor(this.tokens.pastelLavenderText)
                        Button(this.pricing.coin.enabled ? '用鸡腿兑换' : '暂未开放')
                          .width('100%')
                          .height(34)
                          .fontSize(12)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.tokens.brandOnSolid)
                          .backgroundColor(this.tokens.brandPrimary)
                          .borderRadius(12)
                          .enabled(this.pricing.coin.enabled && !this.buying)
                          .onClick(() => {
                            this.confirmCurrency = 'coin';
                          })
                      }
                      .layoutWeight(1)
                      .padding(12)
                      .backgroundColor(this.tokens.pastelLavenderBg)
                      .borderRadius(16)
                      .alignItems(HorizontalAlign.Start)
                    }

                    if (this.pricing.stardust !== null) {
                      Column({ space: 8 }) {
                        Text('星辰兑换')
                          .fontSize(11.5)
                          .fontColor(this.tokens.pastelCyanText)
                        Text(`${this.pricing.stardust.cost} 星辰`)
                          .fontSize(18)
                          .fontWeight(FontWeight.Bold)
                          .fontFamily(ThemeManager.MONO_FONT)
                          .fontColor(this.tokens.pastelCyanText)
                        Button(this.pricing.stardust.enabled ? '用星辰兑换' : '暂未开放')
                          .width('100%')
                          .height(34)
                          .fontSize(12)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.tokens.brandOnSolid)
                          .backgroundColor(this.tokens.brandPrimary)
                          .borderRadius(12)
                          .enabled(this.pricing.stardust.enabled && !this.buying)
                          .onClick(() => {
                            this.confirmCurrency = 'stardust';
                          })
                      }
                      .layoutWeight(1)
                      .padding(12)
                      .backgroundColor(this.tokens.pastelCyanBg)
                      .borderRadius(16)
                      .alignItems(HorizontalAlign.Start)
                    }
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding(16)
              .backgroundColor(this.tokens.bgCard)
              .borderRadius(ThemeManager.CARD_RADIUS_LG)
              .border({ width: 0.8, color: this.tokens.borderSubtle })
              .shadow({ radius: 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })

              // Purchased codes list
              Column({ space: 10 }) {
                Row() {
                  Text(`我的邀请码 (${this.total})`)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tokens.textPrimary)
                  Blank()
                  Text('点击卡片复制')
                    .fontSize(11)
                    .fontColor(this.tokens.textMuted)
                }
                .width('100%')

                if (this.codes.length === 0) {
                  Text(this.loading ? '正在加载邀请码...' : '暂无已兑换的邀请码')
                    .fontSize(12.5)
                    .fontColor(this.tokens.textMuted)
                    .width('100%')
                    .textAlign(TextAlign.Center)
                    .padding({ top: 20, bottom: 20 })
                } else {
                  ForEach(this.codes, (item: InviteCodeItem) => {
                    Row({ space: 10 }) {
                      Column({ space: 3 }) {
                        Text(item.code)
                          .fontSize(13)
                          .fontFamily(ThemeManager.MONO_FONT)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(item.applied ? this.tokens.textMuted : this.tokens.textPrimary)
                          .decoration({
                            type: item.applied ? TextDecorationType.LineThrough : TextDecorationType.None
                          })
                        if (item.createdAtText.length > 0) {
                          Text(item.createdAtText.slice(0, 16).replace('T', ' '))
                            .fontSize(10.5)
                            .fontFamily(ThemeManager.MONO_FONT)
                            .fontColor(this.tokens.textMuted)
                        }
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Text(item.applied ? '已使用' : '可用')
                        .fontSize(11)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(item.applied ? this.tokens.textMuted : this.tokens.statusOkText)
                        .backgroundColor(item.applied ? this.tokens.bgCard : this.tokens.statusOkBg)
                        .borderRadius(8)
                        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    }
                    .width('100%')
                    .padding(12)
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(14)
                    .onClick(() => this.copyCode(item.code))
                  }, (item: InviteCodeItem) => item.code)
                }
              }
              .width('100%')
              .padding(16)
              .backgroundColor(this.tokens.bgCard)
              .borderRadius(ThemeManager.CARD_RADIUS_LG)
              .border({ width: 0.8, color: this.tokens.borderSubtle })
              .shadow({ radius: 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })
            }
          }
          .padding({ left: 16, right: 16, top: 4, bottom: this.safeAreaBottom + 24 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.tokens.bgPage)

      // Confirmation overlay before spending
      if (this.confirmCurrency.length > 0) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#7A0C181C')
            .onClick(() => {
              this.confirmCurrency = '';
            })

          Column({ space: 14 }) {
            Text('确认兑换邀请码？')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.textPrimary)

            Text(
              this.confirmCurrency === 'coin'
                ? `本次将消耗 ${this.pricing.coin?.cost ?? 0} 鸡腿购买 1 个 NodeSeek 邀请码，兑换后不可退回。`
                : `本次将消耗 ${this.pricing.stardust?.cost ?? 0} 星辰购买 1 个 NodeSeek 邀请码，兑换后不可退回。`
            )
              .fontSize(13)
              .lineHeight(20)
              .fontColor(this.tokens.textSecondary)

            Row({ space: 10 }) {
              Button('取消')
                .layoutWeight(1)
                .height(40)
                .fontSize(13)
                .fontColor(this.tokens.textSecondary)
                .backgroundColor(this.tokens.bgElevated)
                .borderRadius(14)
                .onClick(() => {
                  this.confirmCurrency = '';
                })

              Button('确认兑换')
                .layoutWeight(1)
                .height(40)
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tokens.brandOnSolid)
                .backgroundColor(this.tokens.brandPrimary)
                .borderRadius(14)
                .onClick(() => {
                  const cur = this.confirmCurrency;
                  if (cur === 'coin' || cur === 'stardust') {
                    void this.executeBuy(cur);
                  }
                })
            }
            .width('100%')
          }
          .width('84%')
          .constraintSize({ maxWidth: 360 })
          .padding(20)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(22)
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}
