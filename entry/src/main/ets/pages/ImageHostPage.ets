import promptAction from '@ohos.promptAction';
import pasteboard from '@ohos.pasteboard';
import { LIGHT_TOKENS, ThemeManager, ThemeTokens } from '../common/Theme';
import {
  HostedImageItem,
  IMAGE_HOST_PROVIDERS,
  ImageHostProviderId,
  ImageHostProviderMeta,
  ImageHostService,
  ProviderSavedConfig
} from '../services/ImageHostService';

/**
 * Native Image Host management page modeled after Nodyssey's ImageHostScreen:
 * - 6 provider chips (NodeImage, Lsky Pro, EasyImage, SM.MS, imgbb, Custom)
 * - Connection card with masked key, one-tap NodeImage cAuth key sync, disconnect, manual key editor
 * - Native HarmonyOS PhotoViewPicker direct upload
 * - Uploaded images grid with thumbnail, total count & size, copy Markdown, and real remote delete
 */
@Component
export struct ImageHostPage {
  @Prop tokens: ThemeTokens = LIGHT_TOKENS;
  onBack: () => void = () => {};
  onOpenExternalUrl: (url: string) => void = () => {};

  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;

  private readonly service: ImageHostService = ImageHostService.getInstance();

  @State activeProvider: ImageHostProviderId = 'nodeimage';
  @State connected: boolean = false;
  @State maskedKey: string = '';
  @State showManualEditor: boolean = false;

  // Form inputs
  @State inputSiteUrl: string = '';
  @State inputToken: string = '';
  @State inputFileField: string = 'file';
  @State inputHeaderName: string = '';
  @State inputHeaderValue: string = '';
  @State inputFormFields: string = '';
  @State inputUrlPath: string = 'url';
  @State inputUrlPrefix: string = '';

  // Async states
  @State syncingKey: boolean = false;
  @State uploading: boolean = false;
  @State loadingList: boolean = false;
  @State deletingId: string = '';
  @State errorMessage: string = '';
  @State images: HostedImageItem[] = [];

  aboutToAppear(): void {
    void this.initPage();
  }

  private async initPage(): Promise<void> {
    await this.service.ensureInitialized();
    this.activeProvider = this.service.getActiveProvider();
    this.syncFormFromService();
    if (this.connected) {
      await this.refreshImages();
    }
  }

  private currentMeta(): ImageHostProviderMeta {
    return ImageHostService.getMeta(this.activeProvider);
  }

  private syncFormFromService(): void {
    const cfg = this.service.getConfig(this.activeProvider);
    this.connected = this.service.isConfigured(this.activeProvider);
    this.inputSiteUrl = cfg.siteUrl;
    this.inputToken = '';
    this.inputFileField = cfg.custom.fileField || 'file';
    this.inputHeaderName = cfg.custom.headerName;
    this.inputHeaderValue = '';
    this.inputFormFields = cfg.custom.formFields;
    this.inputUrlPath = cfg.custom.urlPath || 'url';
    this.inputUrlPrefix = cfg.custom.urlPrefix;
    const secret = this.activeProvider === 'custom'
      ? (cfg.custom.headerValue || cfg.siteUrl)
      : cfg.token;
    this.maskedKey = ImageHostService.maskSecret(secret);
    this.showManualEditor = !this.connected && this.activeProvider !== 'nodeimage';
  }

  private async selectProvider(id: ImageHostProviderId): Promise<void> {
    if (this.activeProvider === id) {
      return;
    }
    this.activeProvider = id;
    this.errorMessage = '';
    this.images = [];
    await this.service.setActiveProvider(id);
    this.syncFormFromService();
    if (this.connected) {
      await this.refreshImages();
    }
  }

  private async handleSyncNodeImageKey(): Promise<void> {
    if (this.syncingKey) {
      return;
    }
    this.syncingKey = true;
    this.errorMessage = '';
    try {
      await this.service.syncNodeImageApiKey();
      this.syncFormFromService();
      this.showManualEditor = false;
      promptAction.showToast({ message: '已同步 NodeImage 密钥并连接成功' });
      await this.refreshImages();
    } catch (e) {
      const msg = (e as Error).message || String(e);
      this.errorMessage = msg;
      promptAction.showToast({ message: msg });
    } finally {
      this.syncingKey = false;
    }
  }

  private async handleSaveManualConfig(): Promise<void> {
    const meta = this.currentMeta();
    const existing = this.service.getConfig(this.activeProvider);
    const nextSite = this.inputSiteUrl.trim();
    const nextToken = this.inputToken.trim().length > 0 ? this.inputToken.trim() : existing.token;
    const nextHeaderVal = this.inputHeaderValue.trim().length > 0
      ? this.inputHeaderValue.trim()
      : existing.custom.headerValue;

    if (meta.needsSiteUrl && !/^https?:\/\/\S+/.test(nextSite)) {
      promptAction.showToast({ message: '请输入合法的 https:// 图床地址' });
      return;
    }
    if (this.activeProvider === 'nodeimage' && !/^[0-9a-fA-F]{32,128}$/.test(nextToken)) {
      promptAction.showToast({ message: 'NodeImage API Key 应为 32~128 位十六进制字符' });
      return;
    }
    if (this.activeProvider !== 'custom' && nextToken.length === 0) {
      promptAction.showToast({ message: '请输入 API Key / Token' });
      return;
    }

    const nextCfg: ProviderSavedConfig = {
      siteUrl: nextSite,
      token: nextToken,
      custom: {
        fileField: this.inputFileField.trim() || 'file',
        headerName: this.inputHeaderName.trim(),
        headerValue: nextHeaderVal,
        formFields: this.inputFormFields,
        urlPath: this.inputUrlPath.trim() || 'url',
        urlPrefix: this.inputUrlPrefix.trim()
      }
    };
    await this.service.saveConfig(this.activeProvider, nextCfg);
    this.syncFormFromService();
    this.showManualEditor = false;
    this.errorMessage = '';
    promptAction.showToast({ message: '图床配置已保存到本机' });
    await this.refreshImages();
  }

  private async handleDisconnect(): Promise<void> {
    await this.service.disconnect(this.activeProvider);
    this.images = [];
    this.errorMessage = '';
    this.syncFormFromService();
    promptAction.showToast({ message: '已断开当前图床连接' });
  }

  private async refreshImages(): Promise<void> {
    if (!this.connected || this.loadingList) {
      return;
    }
    this.loadingList = true;
    this.errorMessage = '';
    try {
      this.images = await this.service.listImages(this.activeProvider);
    } catch (e) {
      this.errorMessage = (e as Error).message || String(e);
    } finally {
      this.loadingList = false;
    }
  }

  private async handlePickAndUpload(): Promise<void> {
    if (this.uploading) {
      return;
    }
    this.uploading = true;
    this.errorMessage = '';
    try {
      const uploaded = await this.service.pickAndUploadImage(this.activeProvider);
      if (uploaded) {
        this.copyMarkdown(uploaded);
        if (this.currentMeta().browsable) {
          await this.refreshImages();
        } else {
          this.images = [uploaded, ...this.images];
        }
      }
    } catch (e) {
      const msg = (e as Error).message || String(e);
      this.errorMessage = msg;
      promptAction.showToast({ message: msg });
    } finally {
      this.uploading = false;
    }
  }

  private async handleDeleteImage(item: HostedImageItem): Promise<void> {
    if (this.deletingId.length > 0) {
      return;
    }
    this.deletingId = item.id;
    try {
      await this.service.deleteImage(item, this.activeProvider);
      this.images = this.images.filter((x: HostedImageItem) => x.id !== item.id);
      promptAction.showToast({ message: '已删除图片' });
    } catch (e) {
      promptAction.showToast({ message: (e as Error).message || '删除失败' });
    } finally {
      this.deletingId = '';
    }
  }

  private copyMarkdown(item: HostedImageItem): void {
    const md = `![${item.fileName || 'image'}](${item.url})`;
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, md);
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制 Markdown 图片外链' });
    } catch (_e) {
      promptAction.showToast({ message: '复制失败' });
    }
  }

  private totalBytes(): number {
    let total = 0;
    for (let i = 0; i < this.images.length; i++) {
      total += this.images[i].sizeBytes;
    }
    return total;
  }

  build() {
    Column() {
      // Top Navigation Bar: ← 图床  [↻]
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

          Text('图床')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
        }

        Blank()

        Stack() {
          if (this.loadingList) {
            LoadingProgress().width(18).height(18).color(this.tokens.brandPrimary)
          } else {
            SymbolGlyph($r('sys.symbol.arrow_2_circlepath'))
              .fontSize(19)
              .fontColor([this.tokens.textPrimary])
          }
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.tokens.bgCard)
        .onClick(() => {
          void this.refreshImages();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.safeAreaTop + 8, bottom: 10 })

      Scroll() {
        Column({ space: 12 }) {
          // Card 1: 图床服务 (6 provider chips matching screenshot)
          Column({ space: 10 }) {
            Text('图床服务')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.textPrimary)
              .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(IMAGE_HOST_PROVIDERS, (p: ImageHostProviderMeta) => {
                Row({ space: 5 }) {
                  if (this.activeProvider === p.id) {
                    Text('✓')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.tokens.brandPrimary)
                  }
                  Text(p.label)
                    .fontSize(12.5)
                    .fontWeight(this.activeProvider === p.id ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.activeProvider === p.id ? this.tokens.brandPrimary : this.tokens.textPrimary)
                }
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .backgroundColor(this.activeProvider === p.id ? this.tokens.brandSoft : this.tokens.bgElevated)
                .borderRadius(10)
                .border({
                  width: this.activeProvider === p.id ? 1.2 : 0.6,
                  color: this.activeProvider === p.id ? this.tokens.brandPrimary : this.tokens.borderSubtle
                })
                .onClick(() => {
                  void this.selectProvider(p.id);
                })
              }, (p: ImageHostProviderMeta) => p.id)
            }
            .width('100%')

            Text(this.currentMeta().hint)
              .fontSize(11.5)
              .lineHeight(17)
              .fontColor(this.tokens.textSecondary)
              .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(ThemeManager.CARD_RADIUS_LG)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
          .shadow({ radius: 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })

          // Card 2: 连接 & 密钥同步 & 相册上传
          Column({ space: 12 }) {
            Row() {
              Text('连接')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tokens.textPrimary)
              Blank()
              Text(this.connected ? '✓ 已连接' : '未连接')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.connected ? this.tokens.statusOkText : this.tokens.textMuted)
                .backgroundColor(this.connected ? this.tokens.statusOkBg : this.tokens.bgElevated)
                .borderRadius(8)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            }
            .width('100%')

            if (this.connected) {
              Row() {
                Text(this.maskedKey || this.inputSiteUrl || '已配置')
                  .fontSize(12.5)
                  .fontFamily(ThemeManager.MONO_FONT)
                  .fontColor(this.tokens.textSecondary)
                Blank()
                Text('Local')
                  .fontSize(10.5)
                  .fontFamily(ThemeManager.MONO_FONT)
                  .fontColor(this.tokens.textMuted)
                  .backgroundColor(this.tokens.bgElevated)
                  .borderRadius(6)
                  .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              }
              .width('100%')
            }

            // Primary action buttons row (matching screenshot: 断开 | 同步密钥 or 一键连接)
            if (this.activeProvider === 'nodeimage') {
              Row({ space: 10 }) {
                if (this.connected) {
                  Button('断开')
                    .layoutWeight(1)
                    .height(42)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.tokens.textPrimary)
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(21)
                    .onClick(() => {
                      void this.handleDisconnect();
                    })
                }

                Button(this.syncingKey ? '正在同步密钥...' : (this.connected ? '同步密钥' : '用论坛账号一键连接'))
                  .layoutWeight(1)
                  .height(42)
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tokens.brandOnSolid)
                  .backgroundColor(this.tokens.brandPrimary)
                  .borderRadius(21)
                  .enabled(!this.syncingKey)
                  .onClick(() => {
                    void this.handleSyncNodeImageKey();
                  })
              }
              .width('100%')
            } else if (this.connected) {
              Button('断开连接')
                .width('100%')
                .height(40)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tokens.textPrimary)
                .backgroundColor(this.tokens.bgElevated)
                .borderRadius(20)
                .onClick(() => {
                  void this.handleDisconnect();
                })
            }

            // Direct album picker upload button when connected
            if (this.connected) {
              Button(this.uploading ? '正在上传图片...' : '从相册选择图片上传（自动复制 Markdown）')
                .width('100%')
                .height(42)
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tokens.pastelCyanText)
                .backgroundColor(this.tokens.pastelCyanBg)
                .borderRadius(16)
                .enabled(!this.uploading)
                .onClick(() => {
                  void this.handlePickAndUpload();
                })
            }

            // Expandable manual API Key / Server editor
            Row({ space: 4 }) {
              Text(this.connected ? '手动更换 API Key / 配置' : '手动填写 API Key / 配置')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tokens.brandPrimary)
              SymbolGlyph(this.showManualEditor ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                .fontSize(12)
                .fontColor([this.tokens.brandPrimary])
            }
            .width('100%')
            .padding({ top: 2, bottom: 2 })
            .onClick(() => {
              this.showManualEditor = !this.showManualEditor;
            })

            if (this.showManualEditor) {
              Column({ space: 8 }) {
                if (this.currentMeta().needsSiteUrl) {
                  TextInput({
                    placeholder: this.currentMeta().sitePlaceholder || 'https://img.example.com',
                    text: this.inputSiteUrl
                  })
                    .height(40)
                    .fontSize(12.5)
                    .fontFamily(ThemeManager.MONO_FONT)
                    .fontColor(this.tokens.textPrimary)
                    .placeholderColor(this.tokens.textMuted)
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(12)
                    .padding({ left: 12, right: 12 })
                    .onChange((v: string) => {
                      this.inputSiteUrl = v;
                    })
                }

                if (this.activeProvider !== 'custom') {
                  TextInput({
                    placeholder: this.currentMeta().tokenPlaceholder || '粘贴 API Key / Token',
                    text: this.inputToken
                  })
                    .type(InputType.Password)
                    .height(40)
                    .fontSize(12.5)
                    .fontFamily(ThemeManager.MONO_FONT)
                    .fontColor(this.tokens.textPrimary)
                    .placeholderColor(this.tokens.textMuted)
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(12)
                    .padding({ left: 12, right: 12 })
                    .onChange((v: string) => {
                      this.inputToken = v;
                    })
                } else {
                  Row({ space: 8 }) {
                    TextInput({ placeholder: '文件字段 (file)', text: this.inputFileField })
                      .layoutWeight(1)
                      .height(38)
                      .fontSize(12)
                      .fontFamily(ThemeManager.MONO_FONT)
                      .fontColor(this.tokens.textPrimary)
                      .backgroundColor(this.tokens.bgElevated)
                      .borderRadius(10)
                      .onChange((v: string) => {
                        this.inputFileField = v;
                      })
                    TextInput({ placeholder: 'JSON 路径 (data.url)', text: this.inputUrlPath })
                      .layoutWeight(1.3)
                      .height(38)
                      .fontSize(12)
                      .fontFamily(ThemeManager.MONO_FONT)
                      .fontColor(this.tokens.textPrimary)
                      .backgroundColor(this.tokens.bgElevated)
                      .borderRadius(10)
                      .onChange((v: string) => {
                        this.inputUrlPath = v;
                      })
                  }
                  .width('100%')

                  Row({ space: 8 }) {
                    TextInput({ placeholder: '请求头名 (Authorization)', text: this.inputHeaderName })
                      .layoutWeight(1)
                      .height(38)
                      .fontSize(12)
                      .fontFamily(ThemeManager.MONO_FONT)
                      .fontColor(this.tokens.textPrimary)
                      .backgroundColor(this.tokens.bgElevated)
                      .borderRadius(10)
                      .onChange((v: string) => {
                        this.inputHeaderName = v;
                      })
                    TextInput({ placeholder: '请求头值', text: this.inputHeaderValue })
                      .type(InputType.Password)
                      .layoutWeight(1.2)
                      .height(38)
                      .fontSize(12)
                      .fontFamily(ThemeManager.MONO_FONT)
                      .fontColor(this.tokens.textPrimary)
                      .backgroundColor(this.tokens.bgElevated)
                      .borderRadius(10)
                      .onChange((v: string) => {
                        this.inputHeaderValue = v;
                      })
                  }
                  .width('100%')

                  TextInput({ placeholder: '可选：返回相对路径时的 URL 前缀', text: this.inputUrlPrefix })
                    .height(38)
                    .fontSize(12)
                    .fontFamily(ThemeManager.MONO_FONT)
                    .fontColor(this.tokens.textPrimary)
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(10)
                    .onChange((v: string) => {
                      this.inputUrlPrefix = v;
                    })

                  TextArea({ placeholder: '可选：附加表单字段，每行一个 key=value', text: this.inputFormFields })
                    .height(68)
                    .fontSize(12)
                    .fontFamily(ThemeManager.MONO_FONT)
                    .fontColor(this.tokens.textPrimary)
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(10)
                    .onChange((v: string) => {
                      this.inputFormFields = v;
                    })
                }

                Button('保存配置')
                  .width('100%')
                  .height(38)
                  .fontSize(13)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tokens.brandOnSolid)
                  .backgroundColor(this.tokens.brandPrimary)
                  .borderRadius(12)
                  .onClick(() => {
                    void this.handleSaveManualConfig();
                  })
              }
              .width('100%')
            }

            if (this.errorMessage.length > 0) {
              Text(this.errorMessage)
                .fontSize(11.5)
                .fontColor(this.tokens.badgeCoral)
                .width('100%')
            }

            // Bottom subtle website link (only opens browser when explicitly tapped)
            if (this.service.getWebsiteUrl(this.activeProvider).length > 0) {
              Text('打开图床网站')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tokens.brandPrimary)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 4, bottom: 2 })
                .onClick(() => {
                  const target = this.service.getWebsiteUrl(this.activeProvider);
                  if (target.length > 0) {
                    this.onOpenExternalUrl(target);
                  }
                })
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(ThemeManager.CARD_RADIUS_LG)
          .border({ width: 0.8, color: this.tokens.borderSubtle })
          .shadow({ radius: 12, color: this.tokens.shadowColor, offsetX: 0, offsetY: 3 })

          // Card 3: 已上传 · N (Gallery matching screenshot)
          if (this.connected) {
            Column({ space: 10 }) {
              Row() {
                Text(`已上传 · ${this.images.length}`)
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tokens.brandPrimary)
                Blank()
                Text(`共 ${this.images.length} 张 · ${ImageHostService.formatSize(this.totalBytes())}`)
                  .fontSize(11.5)
                  .fontFamily(ThemeManager.MONO_FONT)
                  .fontColor(this.tokens.textSecondary)
              }
              .width('100%')

              if (!this.currentMeta().browsable && this.images.length === 0) {
                Text('当前图床接口仅支持上传，不提供远程图片列表；本机新上传的图片会显示在此处方便复制外链。')
                  .fontSize(12)
                  .lineHeight(18)
                  .fontColor(this.tokens.textMuted)
                  .width('100%')
                  .padding({ top: 12, bottom: 12 })
              } else if (this.loadingList && this.images.length === 0) {
                Column({ space: 8 }) {
                  LoadingProgress().width(28).height(28).color(this.tokens.brandPrimary)
                  Text('正在加载已上传图片...')
                    .fontSize(12)
                    .fontColor(this.tokens.textSecondary)
                }
                .width('100%')
                .padding({ top: 24, bottom: 24 })
                .alignItems(HorizontalAlign.Center)
              } else if (this.images.length === 0) {
                Text('暂无已上传图片，点击上方「从相册选择图片上传」即可直传')
                  .fontSize(12)
                  .fontColor(this.tokens.textMuted)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 20, bottom: 20 })
              } else {
                // Responsive 2-column thumbnail cards with tap-to-copy Markdown & delete icon
                Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
                  ForEach(this.images, (item: HostedImageItem) => {
                    Column({ space: 6 }) {
                      Stack({ alignContent: Alignment.TopEnd }) {
                        Image(item.url)
                          .width('100%')
                          .height(112)
                          .objectFit(ImageFit.Cover)
                          .borderRadius(12)
                          .backgroundColor(this.tokens.bgElevated)

                        // Delete button top-right
                        Stack() {
                          if (this.deletingId === item.id) {
                            LoadingProgress().width(14).height(14).color(this.tokens.badgeCoral)
                          } else {
                            SymbolGlyph($r('sys.symbol.trash'))
                              .fontSize(14)
                              .fontColor([this.tokens.textPrimary])
                          }
                        }
                        .width(28)
                        .height(28)
                        .borderRadius(14)
                        .backgroundColor(this.tokens.glassBg)
                        .margin({ top: 6, right: 6 })
                        .onClick(() => {
                          void this.handleDeleteImage(item);
                        })
                      }
                      .width('100%')

                      Column({ space: 2 }) {
                        Text(item.fileName || item.id)
                          .fontSize(11)
                          .fontColor(this.tokens.textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                        Row() {
                          Text(ImageHostService.formatSize(item.sizeBytes))
                            .fontSize(10)
                            .fontFamily(ThemeManager.MONO_FONT)
                            .fontColor(this.tokens.textMuted)
                          Blank()
                          Text('点此复制')
                            .fontSize(10)
                            .fontColor(this.tokens.brandPrimary)
                        }
                        .width('100%')
                      }
                      .padding({ left: 4, right: 4, bottom: 4 })
                    }
                    .width('48.5%')
                    .padding(6)
                    .margin({ bottom: 10 })
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(14)
                    .onClick(() => this.copyMarkdown(item))
                  }, (item: HostedImageItem) => `img_${item.id}`)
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
  }
}
