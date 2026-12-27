import { AppPalette } from '../theme/AppTheme';
import { ReadingPosition } from '../model/ForumModels';

@Component
export struct PageJumpSheet {
  @Prop currentPage: number = 1;
  @Prop totalPages: number = 1;
  @Prop lastRead: ReadingPosition | null = null;
  @Prop palette: AppPalette;
  @State targetPageText: string = '';
  @State targetFloorText: string = '';
  onJumpPage?: (page: number) => void;
  onJumpFloor?: (floor: number) => void;
  onClose?: () => void;

  aboutToAppear(): void {
    this.targetPageText = String(this.currentPage);
  }

  build() {
    Column({ space: 16 }) {
      Row() {
        Text(`跳页与楼层定位（共 ${this.totalPages} 页）`)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .layoutWeight(1)
        Text('关闭')
          .fontSize(14)
          .fontColor(this.palette.textSecondary)
          .onClick(() => {
            if (this.onClose) {
              this.onClose();
            }
          })
      }
      .width('100%')

      if (this.lastRead && (this.lastRead.page > 1 || this.lastRead.floorNumber > 0)) {
        Row() {
          Column({ space: 2 }) {
            Text('上次阅读位置')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette.accentText)
            Text(`第 ${this.lastRead.page} 页 · #${this.lastRead.floorNumber} 楼`)
              .fontSize(12)
              .fontColor(this.palette.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Button('原位返回')
            .height(32)
            .fontSize(12.5)
            .fontColor(this.palette.accentOnSolid)
            .backgroundColor(this.palette.accent)
            .borderRadius(16)
            .onClick(() => {
              if (this.lastRead && this.onJumpFloor) {
                this.onJumpFloor(this.lastRead.floorNumber);
              }
            })
        }
        .width('100%')
        .padding(12)
        .backgroundColor(this.palette.accentSoft)
        .borderRadius(12)
      }

      Row({ space: 8 }) {
        Button('首页')
          .layoutWeight(1)
          .height(36)
          .fontSize(13)
          .fontColor(this.palette.textPrimary)
          .backgroundColor(this.palette.surfaceMuted)
          .borderRadius(12)
          .onClick(() => {
            if (this.onJumpPage) {
              this.onJumpPage(1);
            }
          })
        Button('上一页')
          .layoutWeight(1)
          .height(36)
          .fontSize(13)
          .fontColor(this.palette.textPrimary)
          .backgroundColor(this.palette.surfaceMuted)
          .borderRadius(12)
          .enabled(this.currentPage > 1)
          .onClick(() => {
            if (this.onJumpPage) {
              this.onJumpPage(Math.max(1, this.currentPage - 1));
            }
          })
        Button('下一页')
          .layoutWeight(1)
          .height(36)
          .fontSize(13)
          .fontColor(this.palette.textPrimary)
          .backgroundColor(this.palette.surfaceMuted)
          .borderRadius(12)
          .enabled(this.currentPage < this.totalPages)
          .onClick(() => {
            if (this.onJumpPage) {
              this.onJumpPage(Math.min(this.totalPages, this.currentPage + 1));
            }
          })
        Button('末页')
          .layoutWeight(1)
          .height(36)
          .fontSize(13)
          .fontColor(this.palette.textPrimary)
          .backgroundColor(this.palette.surfaceMuted)
          .borderRadius(12)
          .onClick(() => {
            if (this.onJumpPage) {
              this.onJumpPage(this.totalPages);
            }
          })
      }
      .width('100%')

      Row({ space: 10 }) {
        TextInput({ placeholder: `输入页码 (1-${this.totalPages})`, text: this.targetPageText })
          .type(InputType.Number)
          .layoutWeight(1)
          .height(40)
          .fontSize(14)
          .fontColor(this.palette.textPrimary)
          .backgroundColor(this.palette.surfaceElevated)
          .borderRadius(12)
          .onChange((val: string) => {
            this.targetPageText = val;
          })
        Button('跳页')
          .height(40)
          .fontSize(14)
          .fontColor(this.palette.accentOnSolid)
          .backgroundColor(this.palette.accent)
          .borderRadius(12)
          .onClick(() => {
            const p = parseInt(this.targetPageText, 10);
            if (!isNaN(p) && p >= 1 && this.onJumpPage) {
              this.onJumpPage(Math.min(this.totalPages, p));
            }
          })
      }
      .width('100%')

      Row({ space: 10 }) {
        TextInput({ placeholder: '输入楼层号（如 25）', text: this.targetFloorText })
          .type(InputType.Number)
          .layoutWeight(1)
          .height(40)
          .fontSize(14)
          .fontColor(this.palette.textPrimary)
          .backgroundColor(this.palette.surfaceElevated)
          .borderRadius(12)
          .onChange((val: string) => {
            this.targetFloorText = val;
          })
        Button('跳楼')
          .height(40)
          .fontSize(14)
          .fontColor(this.palette.accentText)
          .backgroundColor(this.palette.accentSoft)
          .borderRadius(12)
          .onClick(() => {
            const f = parseInt(this.targetFloorText, 10);
            if (!isNaN(f) && f >= 0 && this.onJumpFloor) {
              this.onJumpFloor(f);
            }
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 20, bottom: 28 })
    .backgroundColor(this.palette.surface)
    .borderRadius({ topLeft: 22, topRight: 22 })
  }
}
