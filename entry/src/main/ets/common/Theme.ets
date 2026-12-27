import window from '@ohos.window';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { TerminalThemeMode, ThemeMode, ThemePreset } from '../model/ForumModels';
import { SessionService } from '../services/SessionService';

/**
 * Design Tokens supporting:
 * - Classic Teal-Mist Light (`#EAF1F1` / `#FFFFFF` / `#006874`) & Geek Dark (`#0B0E11` / `#151921` / `#10B981`)
 * - Ink Paper (纸墨) high-contrast monochrome dual mode (Light & Dark) with crisp wireframe borders
 * - Distinct Read-Post Card tint (`bgCardRead` / `borderCardRead`) matching Nodyssey's read highlight
 */
export interface ThemeTokens {
  isDark: boolean;
  isInkPaper: boolean;
  cardBorderWidth: number;
  bgPage: string;
  bgCard: string;
  bgCardRead: string;
  bgElevated: string;
  borderSubtle: string;
  borderCardRead: string;
  shadowColor: string;

  brandPrimary: string;
  brandPrimaryHover: string;
  brandSoft: string;
  brandOnSolid: string;

  textPrimary: string;
  textSecondary: string;
  textMuted: string;
  iconColor: string;
  glassBg: string;

  // Pastel data blocks & tags
  pastelLavenderBg: string;
  pastelLavenderText: string;
  pastelMistBg: string;
  pastelMistText: string;
  pastelCyanBg: string;
  pastelCyanText: string;
  pastelCoralBg: string;
  pastelCoralText: string;
  avatarCoral: string;

  statusOkBg: string;
  statusOkText: string;
  badgeCoral: string;

  // Nested reply / quote visual tokens
  quoteLineColor: string;
  quoteBgStep1: string;
  quoteBgStep2: string;

  // Terminal / Benchmark code surface
  terminalBg: string;
  terminalHeaderBg: string;
  terminalText: string;
  terminalAccent: string;
}

export interface TerminalColorSpec {
  bg: string;
  headerBg: string;
  text: string;
  accent: string;
  border: string;
  chipBg: string;
  chipText: string;
  copyBg: string;
  copyText: string;
}

export const LIGHT_TOKENS: ThemeTokens = {
  isDark: false,
  isInkPaper: false,
  cardBorderWidth: 0.8,
  bgPage: '#EAF1F1',
  bgCard: '#FFFFFF',
  bgCardRead: '#D8E3FB',
  bgElevated: '#F2F7F7',
  borderSubtle: '#14006874',
  borderCardRead: '#554B79C8',
  shadowColor: '#0D0A4A52',

  brandPrimary: '#006874',
  brandPrimaryHover: '#00545E',
  brandSoft: '#1A006874',
  brandOnSolid: '#FFFFFF',

  textPrimary: '#182431',
  textSecondary: '#5B6B73',
  textMuted: '#8A99A1',
  iconColor: '#1E293B',
  glassBg: '#EBFFFFFF',

  pastelLavenderBg: '#E3E1FD',
  pastelLavenderText: '#312E81',
  pastelMistBg: '#D3E6EC',
  pastelMistText: '#134E4A',
  pastelCyanBg: '#BBEBFF',
  pastelCyanText: '#005266',
  pastelCoralBg: '#FFE4E8',
  pastelCoralText: '#C2185B',
  avatarCoral: '#D45B7A',

  statusOkBg: '#2410B981',
  statusOkText: '#059669',
  badgeCoral: '#E11D48',

  quoteLineColor: '#006874',
  quoteBgStep1: '#F2F7F8',
  quoteBgStep2: '#E7F0F2',

  terminalBg: '#152026',
  terminalHeaderBg: '#1B2930',
  terminalText: '#CBE7EE',
  terminalAccent: '#2DD4BF'
};

export const DARK_TOKENS: ThemeTokens = {
  isDark: true,
  isInkPaper: false,
  cardBorderWidth: 0.8,
  bgPage: '#0B0E11',
  bgCard: '#151921',
  bgCardRead: '#202D45',
  bgElevated: '#1D2430',
  borderSubtle: '#1AFFFFFF',
  borderCardRead: '#5560A5FA',
  shadowColor: '#55000000',

  brandPrimary: '#10B981',
  brandPrimaryHover: '#059669',
  brandSoft: '#2410B981',
  brandOnSolid: '#061510',

  textPrimary: '#EDF2F7',
  textSecondary: '#94A3B8',
  textMuted: '#64748B',
  iconColor: '#CBD5E1',
  glassBg: '#E0151921',

  pastelLavenderBg: '#2E818CF8',
  pastelLavenderText: '#C7D2FE',
  pastelMistBg: '#2410B981',
  pastelMistText: '#A7F3D0',
  pastelCyanBg: '#2938BDF8',
  pastelCyanText: '#BAE6FD',
  pastelCoralBg: '#2EF43F5E',
  pastelCoralText: '#FDA4AF',
  avatarCoral: '#D45B7A',

  statusOkBg: '#2E10B981',
  statusOkText: '#34D399',
  badgeCoral: '#FB7185',

  quoteLineColor: '#10B981',
  quoteBgStep1: '#1A212C',
  quoteBgStep2: '#222B38',

  terminalBg: '#0E1419',
  terminalHeaderBg: '#161F26',
  terminalText: '#CBE7EE',
  terminalAccent: '#10B981'
};

/**
 * 纸墨 (Ink Paper) — Light Mode: high-contrast pure white & black e-ink paper look with crisp borders.
 */
export const INK_LIGHT_TOKENS: ThemeTokens = {
  isDark: false,
  isInkPaper: true,
  cardBorderWidth: 1.2,
  bgPage: '#F5F5F5',
  bgCard: '#FFFFFF',
  bgCardRead: '#E8E8E8',
  bgElevated: '#F0F0F0',
  borderSubtle: '#33000000',
  borderCardRead: '#59000000',
  shadowColor: '#00000000',

  brandPrimary: '#111111',
  brandPrimaryHover: '#000000',
  brandSoft: '#16000000',
  brandOnSolid: '#FFFFFF',

  textPrimary: '#000000',
  textSecondary: '#2E2E2E',
  textMuted: '#666666',
  iconColor: '#111111',
  glassBg: '#F2FFFFFF',

  pastelLavenderBg: '#EFEFEF',
  pastelLavenderText: '#111111',
  pastelMistBg: '#ECECEC',
  pastelMistText: '#111111',
  pastelCyanBg: '#E6E6E6',
  pastelCyanText: '#111111',
  pastelCoralBg: '#FFE5E7',
  pastelCoralText: '#991B1B',
  avatarCoral: '#222222',

  statusOkBg: '#E8E8E8',
  statusOkText: '#111111',
  badgeCoral: '#B91C1C',

  quoteLineColor: '#111111',
  quoteBgStep1: '#F4F4F4',
  quoteBgStep2: '#E9E9E9',

  terminalBg: '#F9F9F9',
  terminalHeaderBg: '#EFEFEF',
  terminalText: '#111111',
  terminalAccent: '#000000'
};

/**
 * 纸墨 (Ink Paper) — Dark Mode: pure OLED black & crisp white wireframe contrast.
 */
export const INK_DARK_TOKENS: ThemeTokens = {
  isDark: true,
  isInkPaper: true,
  cardBorderWidth: 1.2,
  bgPage: '#000000',
  bgCard: '#0A0A0A',
  bgCardRead: '#1B1B1B',
  bgElevated: '#141414',
  borderSubtle: '#40FFFFFF',
  borderCardRead: '#73FFFFFF',
  shadowColor: '#00000000',

  brandPrimary: '#F5F5F5',
  brandPrimaryHover: '#FFFFFF',
  brandSoft: '#24FFFFFF',
  brandOnSolid: '#000000',

  textPrimary: '#FFFFFF',
  textSecondary: '#CCCCCC',
  textMuted: '#8C8C8C',
  iconColor: '#F5F5F5',
  glassBg: '#EB0A0A0A',

  pastelLavenderBg: '#22FFFFFF',
  pastelLavenderText: '#F5F5F5',
  pastelMistBg: '#1EFFFFFF',
  pastelMistText: '#F5F5F5',
  pastelCyanBg: '#26FFFFFF',
  pastelCyanText: '#FFFFFF',
  pastelCoralBg: '#33EF4444',
  pastelCoralText: '#FCA5A5',
  avatarCoral: '#E5E5E5',

  statusOkBg: '#24FFFFFF',
  statusOkText: '#F5F5F5',
  badgeCoral: '#F87171',

  quoteLineColor: '#E5E5E5',
  quoteBgStep1: '#141414',
  quoteBgStep2: '#1F1F1F',

  terminalBg: '#080808',
  terminalHeaderBg: '#141414',
  terminalText: '#F0F0F0',
  terminalAccent: '#FFFFFF'
};

export class ThemeManager {
  static readonly CARD_RADIUS: number = 20;
  static readonly CARD_RADIUS_LG: number = 22;
  static readonly MONO_FONT: string = 'monospace';

  static resolveIsDark(mode: ThemeMode, systemColorMode: number): boolean {
    if (mode === 'dark') {
      return true;
    }
    if (mode === 'light') {
      return false;
    }
    return systemColorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
  }

  static getTokens(mode: ThemeMode, systemColorMode: number, preset: ThemePreset = 'classic'): ThemeTokens {
    const isDark = ThemeManager.resolveIsDark(mode, systemColorMode);
    if (preset === 'ink_paper') {
      return isDark ? INK_DARK_TOKENS : INK_LIGHT_TOKENS;
    }
    return isDark ? DARK_TOKENS : LIGHT_TOKENS;
  }

  static resolveTerminalColors(tokens: ThemeTokens, terminalTheme: TerminalThemeMode): TerminalColorSpec {
    const useLight =
      terminalTheme === 'light' ||
      (terminalTheme === 'follow' && tokens.isInkPaper && !tokens.isDark);
    if (useLight) {
      return {
        bg: '#F8FAFC',
        headerBg: '#EDF2F7',
        text: '#0F172A',
        accent: '#006874',
        border: '#26000000',
        chipBg: '#14000000',
        chipText: '#1E293B',
        copyBg: tokens.isInkPaper ? '#111111' : '#006874',
        copyText: '#FFFFFF'
      };
    }
    return {
      bg: tokens.isInkPaper ? '#0C0C0C' : (tokens.isDark ? '#0E1419' : '#152026'),
      headerBg: tokens.isInkPaper ? '#171717' : (tokens.isDark ? '#161F26' : '#1B2930'),
      text: tokens.isInkPaper ? '#F1F5F9' : '#CBE7EE',
      accent: tokens.isInkPaper ? '#FFFFFF' : (tokens.isDark ? '#10B981' : '#2DD4BF'),
      border: '#1AFFFFFF',
      chipBg: '#1AFFFFFF',
      chipText: '#FFFFFF',
      copyBg: tokens.isInkPaper ? '#FFFFFF' : '#006874',
      copyText: tokens.isInkPaper ? '#000000' : '#FFFFFF'
    };
  }

  /**
   * Localizes NodeSeek relative timestamps (`1s ago`, `3min ago`, `10h 22min ago`, `2days ago`)
   * into concise Simplified Chinese (`刚刚`, `3分钟前`, `10小时前`, `2天前`).
   */
  static localizeTime(raw: string): string {
    const t = (raw ?? '').trim();
    if (t.length === 0) {
      return '';
    }
    const lower = t.toLowerCase();
    if (lower === 'just now' || lower === 'now') {
      return '刚刚';
    }
    const secMatch = /^(\d+)\s*s(?:ec(?:ond)?s?)?\s*ago$/i.exec(t);
    if (secMatch && secMatch[1]) {
      const s = parseInt(secMatch[1], 10);
      return s < 30 ? '刚刚' : `${s}秒前`;
    }
    const minMatch = /^(\d+)\s*min(?:ute)?s?\s*ago$/i.exec(t);
    if (minMatch && minMatch[1]) {
      return `${minMatch[1]}分钟前`;
    }
    const hmMatch = /^(\d+)\s*h(?:our)?s?(?:\s+(\d+)\s*min(?:ute)?s?)?\s*ago$/i.exec(t);
    if (hmMatch && hmMatch[1]) {
      return `${hmMatch[1]}小时前`;
    }
    const dayMatch = /^(\d+)\s*days?\s*ago$/i.exec(t);
    if (dayMatch && dayMatch[1]) {
      return `${dayMatch[1]}天前`;
    }
    const weekMatch = /^(\d+)\s*weeks?\s*ago$/i.exec(t);
    if (weekMatch && weekMatch[1]) {
      return `${weekMatch[1]}周前`;
    }
    const monthMatch = /^(\d+)\s*months?\s*ago$/i.exec(t);
    if (monthMatch && monthMatch[1]) {
      return `${monthMatch[1]}个月前`;
    }
    const yearMatch = /^(\d+)\s*years?\s*ago$/i.exec(t);
    if (yearMatch && yearMatch[1]) {
      return `${yearMatch[1]}年前`;
    }
    return t;
  }

  static applySystemBars(mode: ThemeMode, systemColorMode: number, preset: ThemePreset = 'classic'): void {
    const tokens = ThemeManager.getTokens(mode, systemColorMode, preset);
    SessionService.getInstance().setColorScheme(tokens.isDark);
    try {
      const ws = AppStorage.get<window.WindowStage>('mainWindowStage');
      if (!ws) {
        return;
      }
      const win = ws.getMainWindowSync();
      win.setWindowSystemBarProperties({
        statusBarColor: tokens.bgPage,
        statusBarContentColor: tokens.textPrimary,
        navigationBarColor: tokens.bgCard,
        navigationBarContentColor: tokens.textPrimary
      });
    } catch (_e) {
      // ignore if window not yet ready
    }
  }
}
