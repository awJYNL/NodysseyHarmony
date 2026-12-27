import { AppPalette } from '../theme/AppTheme';

@Component
export struct StatusView {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop primaryActionLabel: string = '';
  @Prop secondaryActionLabel: string = '';
  @Prop isLoading: boolean = false;
  @Prop palette: AppPalette;
  onPrimaryAction?: () => void;
  onSecondaryAction?: () => void;

  build() {
    Column({ space: 12 }) {
      if (this.isLoading) {
        LoadingProgress()
          .width(40)
          .height(40)
          .color(this.palette.accent)
        if (this.title.length > 0) {
          Text(this.title)
            .fontSize(14)
            .fontColor(this.palette.textSecondary)
        }
      } else {
        Text(this.title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .textAlign(TextAlign.Center)

        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(13)
            .fontColor(this.palette.textSecondary)
            .textAlign(TextAlign.Center)
            .lineHeight(20)
            .constraintSize({ maxWidth: 300 })
        }

        Row({ space: 12 }) {
          if (this.primaryActionLabel.length > 0 && this.onPrimaryAction) {
            Button(this.primaryActionLabel)
              .fontSize(14)
              .fontColor(this.palette.accentOnSolid)
              .backgroundColor(this.palette.accent)
              .borderRadius(20)
              .height(38)
              .padding({ left: 20, right: 20 })
              .onClick(() => {
                if (this.onPrimaryAction) {
                  this.onPrimaryAction();
                }
              })
          }
          if (this.secondaryActionLabel.length > 0 && this.onSecondaryAction) {
            Button(this.secondaryActionLabel)
              .fontSize(14)
              .fontColor(this.palette.accentText)
              .backgroundColor(this.palette.accentSoft)
              .borderRadius(20)
              .height(38)
              .padding({ left: 18, right: 18 })
              .onClick(() => {
                if (this.onSecondaryAction) {
                  this.onSecondaryAction();
                }
              })
          }
        }
        .margin({ top: 6 })
      }
    }
    .width('100%')
    .padding({ top: 56, bottom: 56, left: 24, right: 24 })
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
  }
}
