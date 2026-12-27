import window from '@ohos.window';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { ThemeMode, ThemePreset } from '../model/ForumModels';
import { SessionService } from '../services/SessionService';

export interface AppPalette {
  isDark: boolean;
  canvas: string;
  surface: string;
  surfaceElevated: string;
  surfaceMuted: string;
  barBackground: string;
  border: string;
  divider: string;
  textPrimary: string;
  textSecondary: string;
  textMuted: string;
  accent: string;
  accentSoft: string;
  accentText: string;
  accentOnSolid: string;
  badgeGold: string;
  badgeGoldSoft: string;
  badgeDanger: string;
  badgeDangerSoft: string;
  badgeSuccess: string;
  badgeSuccessSoft: string;
  quoteBar: string;
  quoteBg: string;
  codeBg: string;
  codeText: string;
  unreadDot: string;
}

const LIGHT_PALETTE: AppPalette = {
  isDark: false,
  canvas: '#F2F4F7',
  surface: '#FFFFFF',
  surfaceElevated: '#F8FAFC',
  surfaceMuted: '#EBEEF3',
  barBackground: '#F7FFFFFF',
  border: '#E3E8EF',
  divider: '#ECEFF4',
  textPrimary: '#14181F',
  textSecondary: '#546070',
  textMuted: '#8894A4',
  accent: '#1D6A7D',
  accentSoft: '#E3F2F6',
  accentText: '#145565',
  accentOnSolid: '#FFFFFF',
  badgeGold: '#B86E00',
  badgeGoldSoft: '#FFF3DC',
  badgeDanger: '#C93636',
  badgeDangerSoft: '#FDECEC',
  badgeSuccess: '#167D4F',
  badgeSuccessSoft: '#E4F6EE',
  quoteBar: '#1D6A7D',
  quoteBg: '#F4F8FA',
  codeBg: '#161B22',
  codeText: '#E6EDF3',
  unreadDot: '#E5484D'
};

const DARK_PALETTE: AppPalette = {
  isDark: true,
  canvas: '#0D1117',
  surface: '#161B22',
  surfaceElevated: '#1E2530',
  surfaceMuted: '#242C38',
  barBackground: '#F2161B22',
  border: '#28313F',
  divider: '#222A36',
  textPrimary: '#EDF2F7',
  textSecondary: '#9AA6B6',
  textMuted: '#687588',
  accent: '#4FB4CA',
  accentSoft: '#16343D',
  accentText: '#8CD7E8',
  accentOnSolid: '#08181D',
  badgeGold: '#F2B041',
  badgeGoldSoft: '#352712',
  badgeDanger: '#F26B6B',
  badgeDangerSoft: '#381B1D',
  badgeSuccess: '#49C789',
  badgeSuccessSoft: '#133325',
  quoteBar: '#4FB4CA',
  quoteBg: '#1B222C',
  codeBg: '#0B0F14',
  codeText: '#E6EDF3',
  unreadDot: '#FF6369'
};

const INK_LIGHT_PALETTE: AppPalette = {
  isDark: false,
  canvas: '#F5F5F5',
  surface: '#FFFFFF',
  surfaceElevated: '#F2F2F2',
  surfaceMuted: '#E8E8E8',
  barBackground: '#F7FFFFFF',
  border: '#33000000',
  divider: '#22000000',
  textPrimary: '#000000',
  textSecondary: '#2E2E2E',
  textMuted: '#666666',
  accent: '#111111',
  accentSoft: '#EAEAEA',
  accentText: '#111111',
  accentOnSolid: '#FFFFFF',
  badgeGold: '#333333',
  badgeGoldSoft: '#EFEFEF',
  badgeDanger: '#B91C1C',
  badgeDangerSoft: '#FEE2E2',
  badgeSuccess: '#111111',
  badgeSuccessSoft: '#E8E8E8',
  quoteBar: '#111111',
  quoteBg: '#F4F4F4',
  codeBg: '#F8FAFC',
  codeText: '#111111',
  unreadDot: '#B91C1C'
};

const INK_DARK_PALETTE: AppPalette = {
  isDark: true,
  canvas: '#000000',
  surface: '#0A0A0A',
  surfaceElevated: '#141414',
  surfaceMuted: '#1E1E1E',
  barBackground: '#F20A0A0A',
  border: '#40FFFFFF',
  divider: '#26FFFFFF',
  textPrimary: '#FFFFFF',
  textSecondary: '#CCCCCC',
  textMuted: '#8C8C8C',
  accent: '#F5F5F5',
  accentSoft: '#24FFFFFF',
  accentText: '#FFFFFF',
  accentOnSolid: '#000000',
  badgeGold: '#E5E5E5',
  badgeGoldSoft: '#22FFFFFF',
  badgeDanger: '#F87171',
  badgeDangerSoft: '#33EF4444',
  badgeSuccess: '#F5F5F5',
  badgeSuccessSoft: '#24FFFFFF',
  quoteBar: '#E5E5E5',
  quoteBg: '#141414',
  codeBg: '#0C0C0C',
  codeText: '#F0F0F0',
  unreadDot: '#F87171'
};

export class AppTheme {
  static resolveIsDark(themeMode: ThemeMode, systemColorMode: number): boolean {
    if (themeMode === 'dark') {
      return true;
    }
    if (themeMode === 'light') {
      return false;
    }
    return systemColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  static getPalette(themeMode: ThemeMode, systemColorMode: number, preset: ThemePreset = 'classic'): AppPalette {
    const isDark = AppTheme.resolveIsDark(themeMode, systemColorMode);
    if (preset === 'ink_paper') {
      return isDark ? INK_DARK_PALETTE : INK_LIGHT_PALETTE;
    }
    return isDark ? DARK_PALETTE : LIGHT_PALETTE;
  }

  static applySystemChrome(themeMode: ThemeMode, systemColorMode: number, preset: ThemePreset = 'classic'): void {
    const pal = AppTheme.getPalette(themeMode, systemColorMode, preset);
    SessionService.getInstance().setColorScheme(pal.isDark);
    try {
      const ws = AppStorage.get<window.WindowStage>('mainWindowStage');
      if (!ws) {
        return;
      }
      const mainWin = ws.getMainWindowSync();
      mainWin.setWindowSystemBarProperties({
        statusBarColor: pal.canvas,
        statusBarContentColor: pal.textPrimary,
        navigationBarColor: pal.surface,
        navigationBarContentColor: pal.textPrimary
      });
    } catch (_e) {
      // ignore if window not ready
    }
  }

  static isWideWidth(widthVp: number): boolean {
    return widthVp >= 680;
  }
}
