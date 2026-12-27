import pasteboard from '@ohos.pasteboard';
import promptAction from '@ohos.promptAction';
import { TerminalColorSpec, ThemeManager, ThemeTokens } from '../common/Theme';
import { TerminalThemeMode } from '../model/ForumModels';

/**
 * Terminal / Benchmark (融合怪) code block supporting independent terminal color scheme
 * (`follow` | `light` | `dark`) shared between inline post blocks and fullscreen overlay.
 */
@Component
export struct CodeBlockView {
  @Prop code: string = '';
  @Prop title: string = 'bash / 融合怪输出';
  @Prop tokens: ThemeTokens;
  @Prop fontScale: number = 1.0;
  @StorageProp('terminalTheme') terminalTheme: TerminalThemeMode = 'follow';
  onFullscreen?: (code: string, title: string) => void;

  private colors(): TerminalColorSpec {
    return ThemeManager.resolveTerminalColors(this.tokens, this.terminalTheme);
  }

  private copyCode(): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.code);
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制代码块内容' });
    } catch (_e) {
      // ignore
    }
  }

  build() {
    Column() {
      // Header bar
      Row({ space: 8 }) {
        Text(this.title.length > 0 ? this.title : 'bash / 终端输出')
          .fontSize(11)
          .fontFamily(ThemeManager.MONO_FONT)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().accent)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.onFullscreen) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.full_screen'))
              .fontSize(11)
              .fontColor([this.colors().chipText])
            Text('全屏')
              .fontSize(10.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.colors().chipText)
          }
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(6)
          .backgroundColor(this.colors().chipBg)
          .onClick(() => {
            if (this.onFullscreen) {
              this.onFullscreen(this.code, this.title);
            }
          })
        }

        Text('复制')
          .fontSize(10.5)
          .fontFamily(ThemeManager.MONO_FONT)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().copyText)
          .padding({ left: 9, right: 9, top: 3, bottom: 3 })
          .borderRadius(6)
          .backgroundColor(this.colors().copyBg)
          .onClick(() => this.copyCode())
      }
      .width('100%')
      .padding({ left: 12, right: 10, top: 8, bottom: 8 })
      .backgroundColor(this.colors().headerBg)
      .border({ width: { bottom: 0.6 }, color: this.colors().border })

      // Horizontally scrollable monospace terminal body
      Scroll() {
        Text(this.code)
          .fontSize(11.5 * this.fontScale)
          .fontFamily(ThemeManager.MONO_FONT)
          .fontColor(this.colors().text)
          .lineHeight(18 * this.fontScale)
          .padding(12)
          .copyOption(CopyOptions.LocalDevice)
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .align(Alignment.TopStart)
    }
    .width('100%')
    .backgroundColor(this.colors().bg)
    .borderRadius(14)
    .border({ width: 0.9, color: this.colors().border })
    .clip(true)
  }
}

/**
 * Fullscreen terminal overlay modal for benchmark outputs.
 */
@Component
export struct FullscreenCodeModal {
  @Prop code: string = '';
  @Prop title: string = 'bash / 融合怪全屏终端视图';
  @Prop tokens: ThemeTokens;
  @StorageProp('terminalTheme') terminalTheme: TerminalThemeMode = 'follow';
  onClose?: () => void;

  private colors(): TerminalColorSpec {
    return ThemeManager.resolveTerminalColors(this.tokens, this.terminalTheme);
  }

  private copyCode(): void {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.code);
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制终端输出' });
    } catch (_e) {
      // ignore
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#880C181C')
        .onClick(() => {
          if (this.onClose) {
            this.onClose();
          }
        })

      Column({ space: 12 }) {
        Row({ space: 10 }) {
          Text(this.title)
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontFamily(ThemeManager.MONO_FONT)
            .fontColor(this.colors().accent)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Button('复制')
            .height(28)
            .fontSize(11.5)
            .fontColor(this.colors().copyText)
            .backgroundColor(this.colors().copyBg)
            .borderRadius(14)
            .padding({ left: 12, right: 12 })
            .onClick(() => this.copyCode())

          Button('关闭')
            .height(28)
            .fontSize(11.5)
            .fontColor(this.colors().chipText)
            .backgroundColor(this.colors().chipBg)
            .borderRadius(14)
            .padding({ left: 12, right: 12 })
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
        }
        .width('100%')

        Scroll() {
          Scroll() {
            Text(this.code)
              .fontSize(11.5)
              .fontFamily(ThemeManager.MONO_FONT)
              .fontColor(this.colors().text)
              .lineHeight(18)
              .padding(12)
              .copyOption(CopyOptions.LocalDevice)
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .align(Alignment.TopStart)
        }
        .width('100%')
        .constraintSize({ minHeight: 200, maxHeight: 460 })
        .backgroundColor(this.colors().headerBg)
        .borderRadius(16)
      }
      .width('100%')
      .constraintSize({ maxWidth: 680 })
      .padding({ left: 16, right: 16, top: 16, bottom: 28 })
      .backgroundColor(this.colors().bg)
      .borderRadius({ topLeft: 24, topRight: 24 })
      .border({ width: 0.9, color: this.colors().border })
    }
    .width('100%')
    .height('100%')
  }
}
