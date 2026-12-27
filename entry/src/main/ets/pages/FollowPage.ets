import promptAction from '@ohos.promptAction';
import { LIGHT_TOKENS, ThemeManager, ThemeTokens } from '../common/Theme';
import { ModelsHelper } from '../model/Models';
import { SiteException } from '../model/SiteError';
import { FollowUserItem, ProfileRepository } from '../services/ProfileRepository';
import { UserAvatarView } from '../components/UserAvatarView';

/**
 * Native Following / Followers page backed by real NodeSeek `/api/fans/follow` & `/api/fans/fans`.
 */
@Component
export struct FollowPage {
  @Prop tokens: ThemeTokens = LIGHT_TOKENS;
  @Prop initialTab: number = 0; // 0 = 我的关注, 1 = 我的粉丝
  onBack: () => void = () => {};
  onOpenUser: (uid: number, name: string) => void = () => {};

  @StorageProp('safeAreaTop') safeAreaTop: number = 38;
  @StorageProp('safeAreaBottom') safeAreaBottom: number = 16;

  private readonly repo: ProfileRepository = ProfileRepository.getInstance();

  @State activeTab: number = 0;
  @State loading: boolean = false;
  @State errorMsg: string = '';
  @State users: FollowUserItem[] = [];
  @State busyUid: number = 0;

  aboutToAppear(): void {
    this.activeTab = this.initialTab === 1 ? 1 : 0;
    void this.loadList();
  }

  private async loadList(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    try {
      this.users = await this.repo.fetchFollowList(this.activeTab === 1);
    } catch (e) {
      this.errorMsg = SiteException.toUserMessage(e as Error);
      this.users = [];
    } finally {
      this.loading = false;
    }
  }

  private async unfollow(item: FollowUserItem): Promise<void> {
    if (this.busyUid > 0) {
      return;
    }
    this.busyUid = item.uid;
    try {
      await this.repo.setFollowRelation(item.uid, false);
      this.users = this.users.filter((u: FollowUserItem) => u.uid !== item.uid);
      promptAction.showToast({ message: `已取消关注 @${item.name}` });
    } catch (e) {
      promptAction.showToast({ message: SiteException.toUserMessage(e as Error) });
    } finally {
      this.busyUid = 0;
    }
  }

  build() {
    Column() {
      // Top bar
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

          Text(this.activeTab === 0 ? '我的关注' : '我的粉丝')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tokens.textPrimary)
        }

        Blank()

        Stack() {
          SymbolGlyph($r('sys.symbol.arrow_2_circlepath'))
            .fontSize(18)
            .fontColor([this.tokens.textPrimary])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.tokens.bgCard)
        .onClick(() => {
          void this.loadList();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.safeAreaTop + 8, bottom: 10 })

      // Segment bar
      Row({ space: 6 }) {
        this.tabPill('我的关注', 0)
        this.tabPill('我的粉丝', 1)
      }
      .width('calc(100% - 32vp)')
      .padding(4)
      .margin({ bottom: 10 })
      .backgroundColor(this.tokens.bgCard)
      .borderRadius(16)
      .shadow({ radius: 10, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })

      if (this.loading) {
        Column({ space: 10 }) {
          LoadingProgress().width(32).height(32).color(this.tokens.brandPrimary)
          Text('正在加载成员列表...')
            .fontSize(12.5)
            .fontColor(this.tokens.textSecondary)
        }
        .width('100%')
        .padding({ top: 64 })
        .alignItems(HorizontalAlign.Center)
        .layoutWeight(1)
      } else if (this.errorMsg.length > 0) {
        Column({ space: 10 }) {
          Text(this.errorMsg)
            .fontSize(13)
            .fontColor(this.tokens.badgeCoral)
            .textAlign(TextAlign.Center)
          Button('重试')
            .height(36)
            .padding({ left: 22, right: 22 })
            .fontSize(13)
            .fontColor(this.tokens.brandOnSolid)
            .backgroundColor(this.tokens.brandPrimary)
            .borderRadius(18)
            .onClick(() => {
              void this.loadList();
            })
        }
        .width('100%')
        .padding({ left: 24, right: 24, top: 64 })
        .alignItems(HorizontalAlign.Center)
        .layoutWeight(1)
      } else if (this.users.length === 0) {
        Column() {
          Text(this.activeTab === 0 ? '你还没有关注任何成员' : '暂时还没有粉丝')
            .fontSize(13)
            .fontColor(this.tokens.textMuted)
        }
        .width('100%')
        .padding({ top: 64 })
        .alignItems(HorizontalAlign.Center)
        .layoutWeight(1)
      } else {
        List({ space: 10 }) {
          ForEach(this.users, (u: FollowUserItem) => {
            ListItem() {
              Row({ space: 12 }) {
                UserAvatarView({
                  imageUrl: u.avatarUrl,
                  displayName: u.name,
                  avatarSize: 42,
                  cornerRadius: 14,
                  fallbackColor: ModelsHelper.pickAvatarColor(u.name)
                })

                Column({ space: 3 }) {
                  Text(u.name)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tokens.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(`UID ${u.uid}`)
                    .fontSize(11)
                    .fontFamily(ThemeManager.MONO_FONT)
                    .fontColor(this.tokens.textMuted)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                if (this.activeTab === 0) {
                  Button(this.busyUid === u.uid ? '...' : '已关注')
                    .height(30)
                    .padding({ left: 12, right: 12 })
                    .fontSize(11.5)
                    .fontColor(this.tokens.textSecondary)
                    .backgroundColor(this.tokens.bgElevated)
                    .borderRadius(15)
                    .onClick(() => {
                      void this.unfollow(u);
                    })
                } else {
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([this.tokens.textMuted])
                }
              }
              .width('100%')
              .padding(13)
              .backgroundColor(this.tokens.bgCard)
              .borderRadius(ThemeManager.CARD_RADIUS)
              .border({ width: 0.8, color: this.tokens.borderSubtle })
              .shadow({ radius: 10, color: this.tokens.shadowColor, offsetX: 0, offsetY: 2 })
              .onClick(() => this.onOpenUser(u.uid, u.name))
            }
          }, (u: FollowUserItem) => `fu_${this.activeTab}_${u.uid}`)

          ListItem() {
            Column().height(this.safeAreaBottom + 24)
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .scrollBar(BarState.Off)
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.tokens.bgPage)
  }

  @Builder
  tabPill(label: string, idx: number) {
    Text(label)
      .fontSize(12.5)
      .fontWeight(this.activeTab === idx ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.activeTab === idx ? this.tokens.brandOnSolid : this.tokens.textSecondary)
      .backgroundColor(this.activeTab === idx ? this.tokens.brandPrimary : Color.Transparent)
      .borderRadius(12)
      .height(34)
      .textAlign(TextAlign.Center)
      .layoutWeight(1)
      .onClick(() => {
        if (this.activeTab !== idx) {
          this.activeTab = idx;
          void this.loadList();
        }
      })
  }
}
