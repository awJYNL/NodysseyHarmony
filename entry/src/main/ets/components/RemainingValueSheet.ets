import { ThemeManager, ThemeTokens } from '../common/Theme';

interface CurrencyOption {
  code: string;
  rate: number;
}

interface CycleOption {
  label: string;
  days: number;
}

const CURRENCIES: CurrencyOption[] = [
  { code: 'USD', rate: 7.25 },
  { code: 'EUR', rate: 7.85 },
  { code: 'CNY', rate: 1.0 }
];

const CYCLES: CycleOption[] = [
  { label: '年付', days: 365 },
  { label: '季付', days: 90 },
  { label: '月付', days: 30 }
];

/**
 * VPS Remaining Value Calculator bottom sheet (`modal-calc`).
 */
@Component
export struct RemainingValueSheet {
  @Prop tokens: ThemeTokens;
  @State currencyIdx: number = 0;
  @State cycleIdx: number = 0;
  @State priceText: string = '49.9';
  @State expiryText: string = '2027-06-24';

  onClose?: () => void;

  private remainingDays(): number {
    const parsed = Date.parse(`${this.expiryText.trim()}T00:00:00`);
    if (isNaN(parsed)) {
      return 0;
    }
    const now = new Date();
    const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
    const diff = Math.round((parsed - todayStart) / (1000 * 60 * 60 * 24));
    return diff > 0 ? diff : 0;
  }

  private remainingValueCny(): string {
    const rate = CURRENCIES[this.currencyIdx].rate;
    const cycleDays = CYCLES[this.cycleIdx].days;
    const price = parseFloat(this.priceText);
    if (isNaN(price) || price <= 0) {
      return '0.00';
    }
    const days = this.remainingDays();
    const val = price * rate * (days / cycleDays);
    return val.toFixed(2);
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

      Column({ space: 14 }) {
        Row() {
          Text('VPS 剩余价值计算器')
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

        // Currency pills
        Column({ space: 6 }) {
          Text('结算币种')
            .fontSize(11.5)
            .fontColor(this.tokens.textSecondary)
          Row({ space: 8 }) {
            ForEach(CURRENCIES, (c: CurrencyOption, idx: number) => {
              Text(`${c.code} (${c.rate})`)
                .fontSize(12)
                .fontFamily(ThemeManager.MONO_FONT)
                .fontWeight(this.currencyIdx === idx ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.currencyIdx === idx ? this.tokens.brandOnSolid : this.tokens.textSecondary)
                .backgroundColor(this.currencyIdx === idx ? this.tokens.brandPrimary : this.tokens.bgElevated)
                .borderRadius(12)
                .height(34)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .onClick(() => {
                  this.currencyIdx = idx;
                })
            }, (c: CurrencyOption) => c.code)
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // Cycle pills
        Column({ space: 6 }) {
          Text('计费周期')
            .fontSize(11.5)
            .fontColor(this.tokens.textSecondary)
          Row({ space: 8 }) {
            ForEach(CYCLES, (cy: CycleOption, idx: number) => {
              Text(cy.label)
                .fontSize(12)
                .fontWeight(this.cycleIdx === idx ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.cycleIdx === idx ? this.tokens.brandOnSolid : this.tokens.textSecondary)
                .backgroundColor(this.cycleIdx === idx ? this.tokens.brandPrimary : this.tokens.bgElevated)
                .borderRadius(12)
                .height(34)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .onClick(() => {
                  this.cycleIdx = idx;
                })
            }, (cy: CycleOption) => cy.label)
          }
          .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // Price & Expiry inputs
        Row({ space: 10 }) {
          Column({ space: 5 }) {
            Text('续费金额')
              .fontSize(11.5)
              .fontColor(this.tokens.textSecondary)
            TextInput({ placeholder: '49.9', text: this.priceText })
              .type(InputType.NUMBER_DECIMAL)
              .height(40)
              .fontSize(13.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.textPrimary)
              .backgroundColor(this.tokens.bgElevated)
              .border({ width: 0.8, color: this.tokens.borderSubtle })
              .borderRadius(12)
              .onChange((v: string) => {
                this.priceText = v;
              })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 5 }) {
            Text('到期日期 (YYYY-MM-DD)')
              .fontSize(11.5)
              .fontColor(this.tokens.textSecondary)
            TextInput({ placeholder: '2027-06-24', text: this.expiryText })
              .height(40)
              .fontSize(13.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.textPrimary)
              .backgroundColor(this.tokens.bgElevated)
              .border({ width: 0.8, color: this.tokens.borderSubtle })
              .borderRadius(12)
              .onChange((v: string) => {
                this.expiryText = v;
              })
          }
          .layoutWeight(1.4)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        // Pastel Cyan Result Card
        Row() {
          Column({ space: 4 }) {
            Row({ space: 4 }) {
              Text('剩余天数：')
                .fontSize(12.5)
                .fontColor(this.tokens.pastelCyanText)
              Text(`${this.remainingDays()}`)
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontFamily(ThemeManager.MONO_FONT)
                .fontColor(this.tokens.pastelCyanText)
              Text('天')
                .fontSize(12.5)
                .fontColor(this.tokens.pastelCyanText)
            }
            Text('按实时参考汇率折算人民币')
              .fontSize(10.5)
              .fontColor(this.tokens.pastelCyanText)
              .opacity(0.8)
          }
          .alignItems(HorizontalAlign.Start)

          Blank()

          Column({ space: 2 }) {
            Text('参考剩余价值')
              .fontSize(10.5)
              .fontColor(this.tokens.pastelCyanText)
              .opacity(0.8)
            Text(`¥ ${this.remainingValueCny()}`)
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.tokens.pastelCyanText)
          }
          .alignItems(HorizontalAlign.End)
        }
        .width('100%')
        .padding(16)
        .backgroundColor(this.tokens.pastelCyanBg)
        .borderRadius(18)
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
