import { LIGHT_TOKENS, ThemeManager, ThemeTokens } from '../common/Theme';
import { SiteException } from '../model/SiteError';
import { ProfileRepository } from '../services/ProfileRepository';

/**
 * Native NodeSeek Terms of Service reading page backed by live `GET /termsofservice`.
 */
@Component
export struct TermsPage {
  @Prop tokens: ThemeTokens = LIGHT_TOKENS;
  onBack: () => void = () => {};

  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;

  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State paragraphs: string[] = [];

  aboutToAppear(): void {
    void this.loadTerms();
  }

  private async loadTerms(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      this.paragraphs = await ProfileRepository.getInstance().fetchTermsParagraphs();
    } catch (e) {
      this.errorMsg = SiteException.toUserMessage(e as Error);
    } finally {
      this.loading = false;
    }
  }

  build() {
    Column() {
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

          Text('NodeSeek 社区服务条款')
            .fontSize(17)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
        }
        Blank()
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.safeAreaTop + 8, bottom: 10 })

      if (this.loading) {
        Column({ space: 10 }) {
          LoadingProgress().width(32).height(32).color(this.tokens.brandPrimary)
          Text('正在加载社区条款...').fontSize(12.5).fontColor(this.tokens.textSecondary)
        }
        .width('100%')
        .padding({ top: 64 })
        .alignItems(HorizontalAlign.Center)
        .layoutWeight(1)
      } else if (this.errorMsg.length > 0) {
        Column({ space: 10 }) {
          Text(this.errorMsg).fontSize(13).fontColor(this.tokens.badgeCoral)
          Button('重试')
            .height(36)
            .padding({ left: 22, right: 22 })
            .fontSize(13)
            .fontColor(this.tokens.brandOnSolid)
            .backgroundColor(this.tokens.brandPrimary)
            .borderRadius(18)
            .onClick(() => {
              void this.loadTerms();
            })
        }
        .width('100%')
        .padding({ top: 64 })
        .alignItems(HorizontalAlign.Center)
        .layoutWeight(1)
      } else {
        Scroll() {
          Column({ space: 10 }) {
            ForEach(this.paragraphs, (para: string, idx: number) => {
              Text(para)
                .fontSize(para.length <= 28 ? 14.5 : 13)
                .fontWeight(para.length <= 28 ? FontWeight.Bold : FontWeight.Regular)
                .fontColor(para.length <= 28 ? this.tokens.textPrimary : this.tokens.textSecondary)
                .lineHeight(21)
                .width('100%')
            }, (_para: string, idx: number) => `tp_${idx}`)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(ThemeManager.CARD_RADIUS_LG)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
        }
        .padding({ left: 16, right: 16, bottom: this.safeAreaBottom + 20 })
        .scrollBar(BarState.Off)
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.tokens.bgPage)
  }
}
