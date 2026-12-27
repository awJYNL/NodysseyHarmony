import pasteboard from '@ohos.pasteboard';
import promptAction from '@ohos.promptAction';
import { NodeSeekSite } from '../model/SiteConfig';
import { EchImageLoader } from '../services/EchImageLoader';

@Component
export struct ImageViewerModal {
  @Prop urls: string[] = [];
  @Prop initialIndex: number = 0;
  @State currentIndex: number = 0;
  @State imgScale: number = 1.0;
  @State displayUrls: string[] = [];
  onClose?: () => void;

  aboutToAppear(): void {
    this.currentIndex = Math.max(0, Math.min(this.initialIndex, Math.max(0, this.urls.length - 1)));
    const initial: string[] = [];
    const loader = EchImageLoader.getInstance();
    for (let i = 0; i < this.urls.length; i++) {
      const u = this.urls[i];
      if (NodeSeekSite.isOwnSiteUrl(u)) {
        initial.push(loader.peekCachedUri(u));
      } else {
        initial.push(u);
      }
    }
    this.displayUrls = initial;
    void this.resolveOwnUrls();
  }

  private async resolveOwnUrls(): Promise<void> {
    const loader = EchImageLoader.getInstance();
    const next = [...this.displayUrls];
    let changed = false;
    for (let i = 0; i < this.urls.length; i++) {
      const u = this.urls[i];
      if (NodeSeekSite.isOwnSiteUrl(u) && (!next[i] || next[i].length === 0)) {
        const local = await loader.resolveImageUri(u);
        if (local.length > 0) {
          next[i] = local;
          changed = true;
        }
      }
    }
    if (changed) {
      this.displayUrls = next;
    }
  }

  private copyUrl(): void {
    const url = this.urls[this.currentIndex] ?? '';
    if (url.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制图片链接' });
    } catch (_e) {
      try {
        promptAction.showToast({ message: '复制失败' });
      } catch (_e2) {
        // ignore
      }
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Swiper() {
        ForEach(this.displayUrls, (uri: string, idx: number) => {
          Stack() {
            if (uri.length > 0) {
              Image(uri)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Contain)
                .scale({ x: this.imgScale, y: this.imgScale })
                .gesture(
                  PinchGesture()
                    .onActionUpdate((event: GestureEvent) => {
                      this.imgScale = Math.max(1.0, Math.min(4.0, event.scale));
                    })
                )
                .onClick(() => {
                  if (this.imgScale > 1.05) {
                    this.imgScale = 1.0;
                  } else if (this.onClose) {
                    this.onClose();
                  }
                })
            } else {
              LoadingProgress().width(34).height(34).color('#FFFFFF')
            }
          }
          .width('100%')
          .height('100%')
        }, (uri: string, idx: number) => `iv_${idx}_${uri}`)
      }
      .index(this.currentIndex)
      .indicator(false)
      .loop(false)
      .width('100%')
      .height('100%')
      .onChange((index: number) => {
        this.currentIndex = index;
        this.imgScale = 1.0;
      })

      Row() {
        Text(`${this.currentIndex + 1} / ${this.urls.length}`)
          .fontSize(14)
          .fontColor('#FFFFFF')
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .backgroundColor('#77000000')
          .borderRadius(16)

        Blank()

        Row({ space: 10 }) {
          Button('复制链接')
            .height(34)
            .fontSize(13)
            .fontColor('#FFFFFF')
            .backgroundColor('#77000000')
            .borderRadius(17)
            .onClick(() => this.copyUrl())

          Button('关闭')
            .height(34)
            .fontSize(13)
            .fontColor('#FFFFFF')
            .backgroundColor('#99000000')
            .borderRadius(17)
            .onClick(() => {
              if (this.onClose) {
                this.onClose();
              }
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 48 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F0000000')
  }
}
