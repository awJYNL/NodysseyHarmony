import promptAction from '@ohos.promptAction';
import { ThemeManager, ThemeTokens } from '../common/Theme';

/**
 * HarmonyOS 2x2 Universal Desktop Service Widget live preview (`modal-widget`).
 */
@Component
export struct DesktopWidgetSheet {
  @Prop tokens: ThemeTokens;
  @Prop drumsticks: number = 344;
  @Prop level: number = 1;
  @Prop checkedIn: boolean = false;
  onCheckIn?: () => void;
  onClose?: () => void;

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

      Column({ space: 16 }) {
        Row() {
          Text('鸿蒙 2×2 桌面万能卡片')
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

        // 2x2 Widget Preview Card
        Column() {
          Row() {
            Text('NodeSeek')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
            Blank()
            Text(`Lv ${this.level}`)
              .fontSize(10.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor('#FFFFFF')
              .backgroundColor('#26FFFFFF')
              .borderRadius(6)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          }
          .width('100%')

          Blank()

          Column({ space: 2 }) {
            Text('🍗 当前鸡腿')
              .fontSize(10.5)
              .fontColor('#CCFFFFFF')
            Text(`${this.drumsticks}`)
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor('#FFFFFF')
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
          .margin({ bottom: 10 })

          Button(this.checkedIn ? '今日已签到 ✓' : '桌面一键签到')
            .width('100%')
            .height(32)
            .fontSize(11.5)
            .fontWeight(FontWeight.Bold)
            .fontColor('#006874')
            .backgroundColor('#FFFFFF')
            .borderRadius(11)
            .onClick(() => {
              if (this.onCheckIn) {
                this.onCheckIn();
              }
            })
        }
        .width(168)
        .height(168)
        .padding(14)
        .borderRadius(26)
        .linearGradient({
          angle: 145,
          colors: [['#006874', 0.0], ['#004A53', 1.0]]
        })
        .shadow({ radius: 20, color: '#44004A53', offsetX: 0, offsetY: 8 })

        Button('添加到鸿蒙桌面')
          .width('100%')
          .height(44)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.brandOnSolid)
          .backgroundColor(this.tokens.brandPrimary)
          .borderRadius(16)
          .onClick(() => {
            try {
              promptAction.showToast({ message: '已发送添加到鸿蒙桌面请求' });
            } catch (_e) {
              // ignore
            }
            if (this.onClose) {
              this.onClose();
            }
          })
      }
      .width('100%')
      .constraintSize({ maxWidth: 460 })
      .padding({ left: 18, right: 18, top: 18, bottom: 28 })
      .backgroundColor(this.tokens.bgCard)
      .borderRadius({ topLeft: 26, topRight: 26 })
      .border({ width: 0.8, color: this.tokens.borderSubtle })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
  }
}
