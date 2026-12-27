import promptAction from '@ohos.promptAction';
import pasteboard from '@ohos.pasteboard';
import { LIGHT_TOKENS, ThemeTokens } from '../common/Theme';
import {
  DOH_PRESETS,
  DohConfig,
  DohPreset,
  DohService,
  NetworkDiagReport,
  TraceCheckResult
} from '../services/DohService';
import { NativeEchService } from '../services/NativeEchService';
import { AvatarDiagResult, EchImageLoader } from '../services/EchImageLoader';
import { NodeSeekSite } from '../model/SiteConfig';

const COLOR_WARN: string = '#D97706';

@Component
export struct NetworkDnsPage {
  @Prop tokens: ThemeTokens = LIGHT_TOKENS;
  onBack: () => void = () => {};

  @StorageProp('statusBarHeight') statusBarHeight: number = 38;
  @StorageProp('navBarHeight') navBarHeight: number = 28;
  @StorageProp('vpnOrProxyActive') vpnOrProxyActive: boolean = false;

  private readonly doh: DohService = DohService.getInstance();

  @State dohEnabled: boolean = true;
  @State providerId: string = 'weishiair';
  @State customUrl: string = '';
  @State customBootstrap: string = '';
  @State strictMode: boolean = true;
  @State useNativeEch: boolean = true;
  @State smartRoute: boolean = true;
  @State includeIPv6: boolean = true;
  @State nativeReady: boolean = false;
  @State statusBanner: string = '';
  @State checking: boolean = false;
  @State report: NetworkDiagReport | null = null;
  @State avatarPngDiag: AvatarDiagResult | null = null;
  @State avatarSvgDiag: AvatarDiagResult | null = null;

  aboutToAppear(): void {
    const cfg = this.doh.getConfig();
    this.dohEnabled = cfg.enabled;
    this.providerId = cfg.providerId;
    this.customUrl = cfg.customUrl;
    this.customBootstrap = cfg.customBootstrap;
    this.strictMode = cfg.strictMode;
    this.useNativeEch = cfg.useNativeEch;
    this.smartRoute = cfg.smartRoute;
    this.includeIPv6 = cfg.includeIPv6;
    this.nativeReady = NativeEchService.getInstance().isAvailable();
    this.statusBanner = this.doh.getLastApplyStatus();
    void this.doh.refreshProxyState(true).then(() => {
      this.statusBanner = this.doh.getLastApplyStatus();
    });
  }

  private async saveConfig(): Promise<void> {
    if (this.dohEnabled && this.providerId === 'custom') {
      if (!DohService.isValidDohUrl(this.customUrl)) {
        promptAction.showToast({ message: '请输入合法的 https://.../dns-query 地址' });
        return;
      }
    }
    const next: DohConfig = {
      enabled: this.dohEnabled,
      providerId: this.providerId,
      customUrl: this.customUrl,
      customBootstrap: this.customBootstrap,
      strictMode: this.strictMode,
      useNativeEch: this.useNativeEch,
      smartRoute: this.smartRoute,
      includeIPv6: this.includeIPv6
    };
    this.statusBanner = await this.doh.saveAndApply(next);
    promptAction.showToast({ message: '已保存并立即生效' });
  }

  private resetCache(): void {
    this.doh.resetSmartRouteCache();
    promptAction.showToast({ message: '已清除本地优选缓存，下次请求将重新竞速' });
  }

  private async runDiag(): Promise<void> {
    if (this.checking) {
      return;
    }
    await this.saveConfig();
    this.checking = true;
    try {
      const loader = EchImageLoader.getInstance();
      const results = await Promise.all([
        this.doh.runDiagnostics(),
        loader.diagnoseAvatar(NodeSeekSite.avatarUrl(1)),
        loader.diagnoseAvatar(NodeSeekSite.avatarUrl(2))
      ]);
      this.report = results[0];
      this.avatarPngDiag = results[1];
      this.avatarSvgDiag = results[2];
    } finally {
      this.checking = false;
    }
  }

  private formatAvatarDiagLine(label: string, d: AvatarDiagResult | null): string {
    if (!d) {
      return `${label}: 未测试`;
    }
    return `${label}: ${d.ok ? 'OK' : 'FAIL'} (${d.latencyMs}ms) | route=${d.route} | HTTP=${d.statusCode} | ct=${d.contentType || '-'} | fmt=${d.format} | bytes=${d.bytes} | pixelMap=${d.pixelMapOk ? d.pixelSize : 'NO'} | uri=${d.uriReady ? 'YES' : 'NO'}${d.error ? ' | err=' + d.error : ''}`;
  }

  private copyReport(): void {
    if (!this.report) {
      return;
    }
    const base = DohService.formatRedactedReport(this.report);
    const lines = [
      base,
      this.formatAvatarDiagLine('PNG 头像自检 (/avatar/1.png)', this.avatarPngDiag),
      this.formatAvatarDiagLine('SVG 头像自检 (/avatar/2.png)', this.avatarSvgDiag)
    ];
    const text = lines.join('\n');
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      promptAction.showToast({ message: '已复制脱敏诊断报告' });
    } catch (_e) {
      promptAction.showToast({ message: '复制失败' });
    }
  }

  @Builder
  private buildTraceCard(title: string, badge: string, trace: TraceCheckResult) {
    Column({ space: 6 }) {
      Row() {
        Row({ space: 6 }) {
          Text(title)
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
          if (badge.length > 0) {
            Text(badge)
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.brandPrimary)
              .backgroundColor(this.tokens.brandSoft)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(6)
          }
        }
        Blank()
        Text(trace.ok ? `连接成功 · ${trace.latencyMs}ms` : `连接失败 · ${trace.latencyMs}ms`)
          .fontSize(11)
          .fontFamily('monospace')
          .fontWeight(FontWeight.Bold)
          .fontColor(trace.ok ? this.tokens.statusOkText : this.tokens.badgeCoral)
      }
      .width('100%')

      if (trace.echStatus.length > 0) {
        Row() {
          Text('TLS ECH 握手')
            .fontSize(12)
            .fontColor(this.tokens.textSecondary)
          Blank()
          Text(trace.echStatus === 'Accepted' ? 'Accepted (真 ECH 生效)' : trace.echStatus)
            .fontSize(12)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Bold)
            .fontColor(trace.echStatus === 'Accepted' ? this.tokens.statusOkText : COLOR_WARN)
        }
        .width('100%')
      }

      if (trace.routeLabel.length > 0) {
        Row() {
          Text('优选线路')
            .fontSize(12)
            .fontColor(this.tokens.textSecondary)
          Blank()
          Text(trace.routeLabel)
            .fontSize(12)
            .fontColor(this.tokens.textPrimary)
        }
        .width('100%')
      }

      if (trace.edgeIp.length > 0) {
        Row() {
          Text('边缘节点 IP')
            .fontSize(12)
            .fontColor(this.tokens.textSecondary)
          Blank()
          Text(trace.edgeIp)
            .fontSize(12)
            .fontFamily('monospace')
            .fontColor(this.tokens.textPrimary)
        }
        .width('100%')
      }

      if (trace.ok) {
        Row() {
          Text('CF SNI 状态')
            .fontSize(12)
            .fontColor(this.tokens.textSecondary)
          Blank()
          Text(trace.sni === 'encrypted' ? 'encrypted (ECH 已隐藏域名)' : trace.sni)
            .fontSize(12)
            .fontFamily('monospace')
            .fontWeight(FontWeight.Bold)
            .fontColor(trace.sni === 'encrypted' ? this.tokens.statusOkText : COLOR_WARN)
        }
        .width('100%')

        Row() {
          Text('协议 / 机房')
            .fontSize(12)
            .fontColor(this.tokens.textSecondary)
          Blank()
          Text(`${trace.tls} · ${trace.httpVersion} · ${trace.colo}`)
            .fontSize(12)
            .fontFamily('monospace')
            .fontColor(this.tokens.textPrimary)
        }
        .width('100%')

        Row() {
          Text('出口 IP（脱敏）')
            .fontSize(12)
            .fontColor(this.tokens.textSecondary)
          Blank()
          Text(DohService.maskIp(trace.ip))
            .fontSize(12)
            .fontFamily('monospace')
            .fontColor(this.tokens.textSecondary)
        }
        .width('100%')
      } else {
        Text(trace.error || '请求失败')
          .fontSize(12)
          .fontColor(this.tokens.badgeCoral)
          .width('100%')
      }
    }
    .width('100%')
    .padding(12)
    .backgroundColor(this.tokens.bgElevated)
    .borderRadius(12)
  }

  build() {
    Column() {
      // Top bar
      Row() {
        Row() {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([this.tokens.textPrimary])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor(this.tokens.bgCard)
        .justifyContent(FlexAlign.Center)
        .onClick(() => this.onBack())

        Text('免代理直连与 ECH 诊断')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tokens.textPrimary)
          .margin({ left: 10 })

        Blank()
      }
      .width('100%')
      .padding({
        left: 16,
        right: 16,
        top: this.statusBarHeight + 8,
        bottom: 10
      })

      Scroll() {
        Column({ space: 12 }) {
          // Engine Banner
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.shield_checkered'))
                .fontSize(20)
                .fontColor([this.nativeReady ? this.tokens.statusOkText : COLOR_WARN])
              Text(this.nativeReady ? 'Rust 原生 ECH 引擎已内置就绪' : 'Rust 原生 ECH 引擎未加载')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tokens.textPrimary)
            }
            Text('内置 rustls + AWS-LC HPKE 真 ECH 引擎与美西/日本本地优选竞速（与 Nodyssey Air iOS 同源架构）。开启后自动并发测速优选节点并缓存 30 分钟，无需代理即可在支持的网络中直连 NodeSeek。')
              .fontSize(12)
              .lineHeight(18)
              .fontColor(this.tokens.textSecondary)

            Text(this.statusBanner)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(this.tokens.brandPrimary)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .backgroundColor(this.tokens.brandSoft)
              .borderRadius(8)
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(18)
          .border({ width: 0.6, color: this.tokens.borderSubtle })

          // Master toggles
          Column({ space: 12 }) {
            Row() {
              Column({ space: 2 }) {
                Text('启用加密 DNS (DoH) 直连')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tokens.textPrimary)
                Text('接管域名解析，避开运营商 DNS 污染与劫持')
                  .fontSize(11)
                  .fontColor(this.tokens.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Toggle({ type: ToggleType.Switch, isOn: this.dohEnabled })
                .selectedColor(this.tokens.brandPrimary)
                .onChange((isOn: boolean) => {
                  this.dohEnabled = isOn;
                })
            }
            .width('100%')

            if (this.dohEnabled) {
              Divider().color(this.tokens.borderSubtle)

              Row() {
                Column({ space: 2 }) {
                  Text('Rust 强制 ECH 传输（推荐）')
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.tokens.textPrimary)
                  Text('由应用内置 rustls 隐藏 TLS SNI；关闭则退回 ArkWeb 通道')
                    .fontSize(11)
                    .fontColor(this.tokens.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.useNativeEch })
                  .selectedColor(this.tokens.brandPrimary)
                  .enabled(this.nativeReady)
                  .onChange((isOn: boolean) => {
                    this.useNativeEch = isOn;
                  })
              }
              .width('100%')

              if (this.useNativeEch && this.doh.isSmartRouteEligible(this.providerId)) {
                Divider().color(this.tokens.borderSubtle)

                Row() {
                  Column({ space: 2 }) {
                    Text('本地优选线路（美西 + 日本竞速）')
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.tokens.textPrimary)
                    Text('并发验证美西与日本节点 ECH 握手，记住最快线路 30 分钟')
                      .fontSize(11)
                      .fontColor(this.tokens.textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Toggle({ type: ToggleType.Switch, isOn: this.smartRoute })
                    .selectedColor(this.tokens.brandPrimary)
                    .onChange((isOn: boolean) => {
                      this.smartRoute = isOn;
                    })
                }
                .width('100%')
              }

              Divider().color(this.tokens.borderSubtle)

              Row() {
                Column({ space: 2 }) {
                  Text('IPv6 双栈解析（AAAA）')
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.tokens.textPrimary)
                  Text('同时查询 IPv4 与 IPv6 候选地址参与连接竞速')
                    .fontSize(11)
                    .fontColor(this.tokens.textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Toggle({ type: ToggleType.Switch, isOn: this.includeIPv6 })
                  .selectedColor(this.tokens.brandPrimary)
                  .onChange((isOn: boolean) => {
                    this.includeIPv6 = isOn;
                  })
              }
              .width('100%')
            }
          }
          .width('100%')
          .padding(14)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(18)
          .border({ width: 0.6, color: this.tokens.borderSubtle })

          // Provider list
          if (this.dohEnabled) {
            Column({ space: 8 }) {
              Text('选择 DoH 解析服务器')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tokens.textPrimary)
                .width('100%')

              ForEach(DOH_PRESETS, (preset: DohPreset) => {
                Row({ space: 10 }) {
                  Column() {
                    if (this.providerId === preset.id) {
                      Column()
                        .width(10)
                        .height(10)
                        .borderRadius(5)
                        .backgroundColor(this.tokens.brandPrimary)
                    }
                  }
                  .width(20)
                  .height(20)
                  .borderRadius(10)
                  .border({
                    width: 1.8,
                    color: this.providerId === preset.id ? this.tokens.brandPrimary : this.tokens.textMuted
                  })
                  .justifyContent(FlexAlign.Center)

                  Column({ space: 2 }) {
                    Text(preset.name)
                      .fontSize(13.5)
                      .fontWeight(this.providerId === preset.id ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.tokens.textPrimary)
                    Text(preset.subtitle)
                      .fontSize(11)
                      .fontColor(this.tokens.textSecondary)
                    if (preset.url.length > 0) {
                      Text(preset.url)
                        .fontSize(10.5)
                        .fontFamily('monospace')
                        .fontColor(this.tokens.textMuted)
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .padding(12)
                .backgroundColor(this.providerId === preset.id ? this.tokens.brandSoft : this.tokens.bgElevated)
                .borderRadius(12)
                .onClick(() => {
                  this.providerId = preset.id;
                })
              }, (preset: DohPreset) => preset.id)

              if (this.providerId === 'custom') {
                Column({ space: 8 }) {
                  TextInput({
                    placeholder: 'https://your-doh.example/dns-query',
                    text: this.customUrl
                  })
                    .height(42)
                    .fontSize(13)
                    .fontFamily('monospace')
                    .fontColor(this.tokens.textPrimary)
                    .placeholderColor(this.tokens.textMuted)
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(10)
                    .onChange((v: string) => {
                      this.customUrl = v;
                    })

                  TextInput({
                    placeholder: '可选 Bootstrap IP（逗号分隔，如 1.1.1.1, 1.0.0.1）',
                    text: this.customBootstrap
                  })
                    .height(42)
                    .fontSize(12)
                    .fontFamily('monospace')
                    .fontColor(this.tokens.textPrimary)
                    .placeholderColor(this.tokens.textMuted)
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(10)
                    .onChange((v: string) => {
                      this.customBootstrap = v;
                    })
                }
                .width('100%')
                .margin({ top: 4 })
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor(this.tokens.bgCard)
            .borderRadius(18)
            .border({ width: 0.6, color: this.tokens.borderSubtle })
          }

          // Action buttons
          Row({ space: 10 }) {
            Button('保存并立即生效')
              .layoutWeight(1)
              .height(44)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tokens.brandOnSolid)
              .backgroundColor(this.tokens.brandPrimary)
              .borderRadius(14)
              .onClick(() => {
                this.saveConfig();
              })

            if (this.dohEnabled && this.useNativeEch && this.smartRoute) {
              Button('重测优选')
                .height(44)
                .padding({ left: 16, right: 16 })
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tokens.brandPrimary)
                .backgroundColor(this.tokens.brandSoft)
                .borderRadius(14)
                .onClick(() => {
                  this.resetCache();
                })
            }
          }
          .width('100%')

          // Diagnostics card
          Column({ space: 10 }) {
            Row() {
              Column({ space: 2 }) {
                Text('免代理直连实时自检')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tokens.textPrimary)
                Text('关闭代理后点击，实测 RFC 8484 ECH 解析与 Rust 握手')
                  .fontSize(11)
                  .fontColor(this.tokens.textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Button(this.checking ? '检测中...' : '开始自检')
                .height(34)
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tokens.brandOnSolid)
                .backgroundColor(this.tokens.brandPrimary)
                .borderRadius(17)
                .enabled(!this.checking)
                .onClick(() => {
                  this.runDiag();
                })
            }
            .width('100%')

            if (this.report !== null) {
              // 1) RFC 8484 Wire DoH lookup
              Column({ space: 6 }) {
                Row() {
                  Text('1. RFC 8484 二进制 DoH 解析')
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tokens.textPrimary)
                  Blank()
                  Text(this.report.dohLookup.ok
                    ? `成功 · ${this.report.dohLookup.latencyMs}ms`
                    : `失败 · ${this.report.dohLookup.latencyMs}ms`)
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.report.dohLookup.ok ? this.tokens.statusOkText : this.tokens.badgeCoral)
                }
                .width('100%')

                Row() {
                  Text('HTTPS (Type 65) ECH 公钥')
                    .fontSize(12)
                    .fontColor(this.tokens.textSecondary)
                  Blank()
                  Text(this.report.dohLookup.hasEchConfig
                    ? `已返回 (${this.report.dohLookup.echBytes} bytes)`
                    : '未返回')
                    .fontSize(12)
                    .fontFamily('monospace')
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.report.dohLookup.hasEchConfig ? this.tokens.statusOkText : COLOR_WARN)
                }
                .width('100%')

                if (this.report.dohLookup.resolvedIps.length > 0) {
                  Text(`解析地址 (TTL ${this.report.dohLookup.ttl}s): ${this.report.dohLookup.resolvedIps.join(', ')}`)
                    .fontSize(11)
                    .fontFamily('monospace')
                    .fontColor(this.tokens.textSecondary)
                    .width('100%')
                }
                if (this.report.dohLookup.error.length > 0) {
                  Text(this.report.dohLookup.error)
                    .fontSize(11)
                    .fontColor(this.tokens.badgeCoral)
                    .width('100%')
                }
              }
              .width('100%')
              .padding(12)
              .backgroundColor(this.tokens.bgElevated)
              .borderRadius(12)

              // 2) Rust Native ECH channel
              this.buildTraceCard('2. Rust 原生 ECH 通道', '主力直连', this.report.rustEchTrace)

              // 3) ArkWeb channel comparison
              this.buildTraceCard('3. ArkWeb 网页通道', '登录/过盾', this.report.arkWebTrace)

              // 4) Avatar PNG + SVG self-check
              if (this.avatarPngDiag !== null || this.avatarSvgDiag !== null) {
                Column({ space: 6 }) {
                  Text('4. 头像解码自检 (PNG + 默认 SVG)')
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tokens.textPrimary)
                    .width('100%')

                  if (this.avatarPngDiag !== null) {
                    Row() {
                      Text('自定义 PNG 头像')
                        .fontSize(12)
                        .fontColor(this.tokens.textSecondary)
                      Blank()
                      Text(this.avatarPngDiag.ok
                        ? `${this.avatarPngDiag.route} · ${this.avatarPngDiag.format.toUpperCase()} ${this.avatarPngDiag.pixelSize} · ${this.avatarPngDiag.latencyMs}ms`
                        : `失败 (${this.avatarPngDiag.error})`)
                        .fontSize(11)
                        .fontFamily('monospace')
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.avatarPngDiag.ok ? this.tokens.statusOkText : this.tokens.badgeCoral)
                    }
                    .width('100%')
                  }

                  if (this.avatarSvgDiag !== null) {
                    Row() {
                      Text('默认卡通 SVG 头像')
                        .fontSize(12)
                        .fontColor(this.tokens.textSecondary)
                      Blank()
                      Text(this.avatarSvgDiag.ok
                        ? `${this.avatarSvgDiag.route} · ${this.avatarSvgDiag.format.toUpperCase()} ${this.avatarSvgDiag.pixelSize} · ${this.avatarSvgDiag.latencyMs}ms`
                        : `失败 (${this.avatarSvgDiag.error})`)
                        .fontSize(11)
                        .fontFamily('monospace')
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.avatarSvgDiag.ok ? this.tokens.statusOkText : this.tokens.badgeCoral)
                    }
                    .width('100%')
                  }
                }
                .width('100%')
                .padding(12)
                .backgroundColor(this.tokens.bgElevated)
                .borderRadius(12)
              }

              Button('复制脱敏诊断报告')
                .width('100%')
                .height(38)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tokens.brandPrimary)
                .backgroundColor(this.tokens.brandSoft)
                .borderRadius(12)
                .onClick(() => {
                  this.copyReport();
                })
            }
          }
          .width('100%')
          .padding(14)
          .backgroundColor(this.tokens.bgCard)
          .borderRadius(18)
          .border({ width: 0.6, color: this.tokens.borderSubtle })

          Text('提示：DoH / ECH 并非 VPN，直连效果取决于当前运营商网络与目标边缘节点可达性。如已开启手机系统代理 / VPN，建议关闭本页开关或按需切换。登录与人机验证页面由 ArkWeb 渲染并与原生通道共享 Cookie。')
            .fontSize(11)
            .lineHeight(17)
            .fontColor(this.tokens.textMuted)
            .width('100%')
            .padding({ left: 4, right: 4, bottom: this.navBarHeight + 16 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.tokens.bgPage)
  }
}
