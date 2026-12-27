import { image } from '@kit.ImageKit';
import { EchImageLoader, ResolvedAvatar } from '../services/EchImageLoader';

const AVATAR_BG_COLORS: string[] = [
  '#D45B7A', '#006874', '#4F46E5', '#0D9488',
  '#3B82F6', '#7C3AED', '#EA580C', '#64748B'
];

/**
 * Universal avatar view backed by `EchImageLoader` v2:
 * - Renders decoded `image.PixelMap` directly (handles PNG/JPEG/WebP/GIF and NodeSeek's default
 *   generated SVG avatars served from `/avatar/<uid>.png`)
 * - Falls back to local `file://<bundleName>/...<trueExt>` URI if PixelMap decode wasn't available
 * - Automatically retries failed avatars when session cookies or VPN/proxy state change
 * - Always displays a crisp colored initial badge underneath while loading or for 404 accounts
 */
@Component
export struct UserAvatarView {
  @Prop @Watch('onImageUrlChanged') imageUrl: string = '';
  @Prop displayName: string = '';
  @Prop avatarSize: number = 36;
  @Prop cornerRadius: number = -1; // -1 means circle (avatarSize / 2)
  @Prop fallbackColor: string = '';

  @StorageProp('sessionGeneration') @Watch('onEnvChanged') sessionGeneration: number = 0;
  @StorageProp('vpnOrProxyActive') @Watch('onEnvChanged') vpnOrProxyActive: boolean = false;

  @State pixelMap: image.PixelMap | null = null;
  @State resolvedUri: string = '';
  @State pixelMapFailed: boolean = false;
  @State uriFailed: boolean = false;

  private loadSeq: number = 0;

  aboutToAppear(): void {
    this.startLoad();
  }

  onImageUrlChanged(): void {
    this.startLoad();
  }

  onEnvChanged(): void {
    const showingPixel = this.pixelMap !== null && !this.pixelMapFailed;
    const showingUri = this.resolvedUri.length > 0 && !this.uriFailed;
    if (!showingPixel && !showingUri && this.imageUrl.trim().length > 0) {
      this.startLoad();
    }
  }

  private startLoad(): void {
    const url = this.imageUrl.trim();
    const seq = ++this.loadSeq;
    this.pixelMapFailed = false;
    this.uriFailed = false;

    if (url.length === 0) {
      this.pixelMap = null;
      this.resolvedUri = '';
      return;
    }

    const loader = EchImageLoader.getInstance();
    const cached = loader.peekCachedAvatar(url);
    if (cached !== null) {
      this.pixelMap = cached.pixelMap;
      this.resolvedUri = cached.uri;
      return;
    }

    this.pixelMap = null;
    this.resolvedUri = '';
    void loader.resolveAvatar(url).then((res: ResolvedAvatar) => {
      if (seq !== this.loadSeq) {
        return;
      }
      this.pixelMap = res.pixelMap;
      this.resolvedUri = res.uri;
    });
  }

  private pickInitial(): string {
    const trimmed = this.displayName.trim();
    if (trimmed.length === 0) {
      return 'N';
    }
    return trimmed.slice(0, 1).toUpperCase();
  }

  private pickColor(): string {
    if (this.fallbackColor.length > 0) {
      return this.fallbackColor;
    }
    let hash = 0;
    for (let i = 0; i < this.displayName.length; i++) {
      hash = (hash * 31 + this.displayName.charCodeAt(i)) >>> 0;
    }
    return AVATAR_BG_COLORS[hash % AVATAR_BG_COLORS.length];
  }

  private effectiveRadius(): number {
    return this.cornerRadius >= 0 ? this.cornerRadius : Math.round(this.avatarSize / 2);
  }

  build() {
    Stack() {
      if (this.pixelMap !== null && !this.pixelMapFailed) {
        Image(this.pixelMap)
          .width(this.avatarSize)
          .height(this.avatarSize)
          .borderRadius(this.effectiveRadius())
          .objectFit(ImageFit.Cover)
          .onError(() => {
            this.pixelMapFailed = true;
          })
      } else if (this.resolvedUri.length > 0 && !this.uriFailed) {
        Image(this.resolvedUri)
          .width(this.avatarSize)
          .height(this.avatarSize)
          .borderRadius(this.effectiveRadius())
          .objectFit(ImageFit.Cover)
          .onError(() => {
            this.uriFailed = true;
          })
      } else {
        Text(this.pickInitial())
          .fontSize(Math.max(10, Math.floor(this.avatarSize * 0.45)))
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
      }
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .borderRadius(this.effectiveRadius())
    .backgroundColor(this.pickColor())
    .clip(true)
  }
}
