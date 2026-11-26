/**
 * 全局常量：作息时间、色板、快捷入口等
 */
import { QuickEntry } from '../model/Models';

/** 一节课的时间段 */
export interface SectionTime {
  index: number;
  start: string;
  end: string;
}

export class Const {
  /** 课表总节次（绍兴大学官方作息 11 节，冬夏令时均为 11 节） */
  static readonly SECTION_COUNT: number = 11;

  /**
   * 夏令时作息（5/1 - 9/30，来源：绍兴大学 2026-2027 学年第一学期校历官方上课时间表）。
   * 每节 45 分钟，1-4 上午 / 5-8 下午 / 9-11 晚上。
   */
  static readonly SECTIONS_SUMMER: SectionTime[] = [
    { index: 1, start: '08:00', end: '08:45' },
    { index: 2, start: '08:50', end: '09:35' },
    { index: 3, start: '09:55', end: '10:40' },
    { index: 4, start: '10:45', end: '11:30' },
    { index: 5, start: '14:00', end: '14:45' },
    { index: 6, start: '14:50', end: '15:35' },
    { index: 7, start: '15:55', end: '16:40' },
    { index: 8, start: '16:45', end: '17:30' },
    { index: 9, start: '19:00', end: '19:45' },
    { index: 10, start: '19:50', end: '20:35' },
    { index: 11, start: '20:40', end: '21:25' }
  ];

  /**
   * 冬令时作息（10/1 - 4/30，来源：绍兴大学校历官方上课时间表）。
   * 下午与晚上较夏令时提前 30 分钟。
   */
  static readonly SECTIONS_WINTER: SectionTime[] = [
    { index: 1, start: '08:00', end: '08:45' },
    { index: 2, start: '08:50', end: '09:35' },
    { index: 3, start: '09:55', end: '10:40' },
    { index: 4, start: '10:45', end: '11:30' },
    { index: 5, start: '13:30', end: '14:15' },
    { index: 6, start: '14:20', end: '15:05' },
    { index: 7, start: '15:25', end: '16:10' },
    { index: 8, start: '16:15', end: '17:00' },
    { index: 9, start: '18:30', end: '19:15' },
    { index: 10, start: '19:20', end: '20:05' },
    { index: 11, start: '20:10', end: '20:55' }
  ];

  /**
   * 默认节次时间表（兼容旧引用；新代码请用 sectionsFor / currentSections）。
   * 固定指向夏令时；按日期切换请调用 currentSections()。
   */
  static readonly SECTIONS: SectionTime[] = Const.SECTIONS_SUMMER;

  /**
   * 按指定日期返回应适用的作息表：
   * 10/1 - 4/30 为冬令时，5/1 - 9/30 为夏令时（绍兴大学校历口径）。
   */
  static sectionsFor(date: Date): SectionTime[] {
    const month: number = date.getMonth() + 1;
    return (month >= 10 || month <= 4) ? Const.SECTIONS_WINTER : Const.SECTIONS_SUMMER;
  }

  /** 按当前系统日期返回作息表（随季节自动切换冬夏令时） */
  static currentSections(): SectionTime[] {
    return Const.sectionsFor(new Date());
  }

  /** 节次所属的时段（上午 / 下午 / 晚上） */
  static readonly SECTION_PERIODS: string[] = [
    '上午', '上午', '上午', '上午',
    '下午', '下午', '下午', '下午',
    '晚上', '晚上', '晚上'
  ];

  static readonly WEEK_LABELS: string[] = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  static readonly WEEK_SHORT: string[] = ['一', '二', '三', '四', '五', '六', '日'];

  /** 课程块背景色板 */
  static readonly COURSE_BG: Resource[] = [
    $r('app.color.course_bg_1'), $r('app.color.course_bg_2'), $r('app.color.course_bg_3'), $r('app.color.course_bg_4'),
    $r('app.color.course_bg_5'), $r('app.color.course_bg_6'), $r('app.color.course_bg_7'), $r('app.color.course_bg_8')
  ];

  /** 课程块文字色板 */
  static readonly COURSE_FG: Resource[] = [
    $r('app.color.course_fg_1'), $r('app.color.course_fg_2'), $r('app.color.course_fg_3'), $r('app.color.course_fg_4'),
    $r('app.color.course_fg_5'), $r('app.color.course_fg_6'), $r('app.color.course_fg_7'), $r('app.color.course_fg_8')
  ];

  /** 首页快捷入口（通知/校历已下放到右上角"消息"入口与日历组件） */
  static readonly QUICK_ENTRIES: QuickEntry[] = [
    { key: 'exam', title: '考试查询', icon: '考试查询', color: $r('app.color.accent_orange') },
    { key: 'academic', title: '学业情况', icon: '学业情况', color: $r('app.color.accent_purple') }
  ];

  /** 页面路由名 */
  static readonly ROUTE_EXAM: string = 'ExamPage';
  static readonly ROUTE_NOTICE: string = 'NoticePage';
  static readonly ROUTE_NOTICE_DETAIL: string = 'NoticeDetailPage';
  static readonly ROUTE_ACADEMIC: string = 'AcademicPage';
  static readonly ROUTE_PRIVACY: string = 'PrivacyPage';
  /** 用户协议页（关于页底部卡片入口） */
  static readonly ROUTE_TERMS: string = 'TermsPage';
  static readonly ROUTE_ABOUT: string = 'AboutPage';
  /** 更新日志（完整历史）页：关于应用页「查看全部更新日志」入口 */
  static readonly ROUTE_CHANGELOG: string = 'ChangelogPage';
  /** 课表原文件（原始导入识别文件）查看页：课表页底部「课表原文件」入口 */
  static readonly ROUTE_COURSE_RAW: string = 'CourseRawPage';
  /** 快捷选课（BETA）：移植自参考项目的正方选课/抢课模块，入口在「我的」学业情况下方 */
  static readonly ROUTE_QUICK_SELECT: string = 'QuickSelectPage';
  static readonly ROUTE_EMPTY_ROOM: string = 'KxjsPage';
  static readonly ROUTE_LOG: string = 'LogPage';
  static readonly ROUTE_WEB_PAGE: string = 'WebViewPage';
  static readonly ROUTE_WALLPAPER: string = 'WallpaperPage';
  /** 背景裁剪页（外观设置 → 背景 → 更换背景，选图后裁剪缩放平移） */
  static readonly ROUTE_BG_CROP: string = 'BackgroundCropPage';
  /** 字体管理页（外观设置 → 字体 → 字体管理） */
  static readonly ROUTE_FONT_MANAGE: string = 'FontManagePage';

  /** 教务系统网址（应用内 WebView 打开） */
  static readonly WEB_PORTAL_URL: string = 'https://jwxt.usx.edu.cn/jwglxt/xtgl/index_initMenu.html';
  /** 统一身份认证登录页（网页版登录入口，CAS 登录后直接回到教务系统） */
  static readonly WEB_LOGIN_URL: string =
    'https://ca.usx.edu.cn/cas/login?service=https%3A%2F%2Fjwxt.usx.edu.cn%2Fsso%2Fddlogin';
  /** 数据服务大厅首页 —— WebSurface 捕获服务大厅会话 Cookie 时使用的查询地址 */
  static readonly SERVICE_HALL_URL: string = 'https://ehall.usx.edu.cn/';
  /** 服务大厅（原「智慧学工」入口，绍兴大学未提供对应应用，统一指向服务大厅） */
  static readonly ZHIHUI_XUEGONG_URL: string = 'https://ehall.usx.edu.cn/';
  /** 统一身份认证 → 教务系统 单点登录入口（教务处首页「教务管理系统」链接） */
  static readonly JW_BRIDGE_FROM_HALL_URL: string = 'https://jwxt.usx.edu.cn/sso/ddlogin';
  /** 【备用】教务系统单点登录入口 */
  static readonly JW_SSO_BRIDGE_URL: string = 'https://jwxt.usx.edu.cn/sso/ddlogin';
  /**
   * 统一身份认证登录页（CAS，service 指向教务系统）——
   *  "网页版登录"目标 URL + 我的页「服务大厅」入口使用 ehall。
   *  登录成功后由 CAS 302 跳到 jwxt.usx.edu.cn/sso/ddlogin 建立教务会话。
   */
  static readonly CAS_LOGIN_URL: string =
    'https://ca.usx.edu.cn/cas/login?service=https%3A%2F%2Fjwxt.usx.edu.cn%2Fsso%2Fddlogin';
  /** 找回密码页（绍兴大学统一身份认证平台，应用内 WebView 打开） */
  static readonly FORGOT_PASSWORD_URL: string =
    'https://ca.usx.edu.cn/security/start/index.html#/business/security/reset_password';
  /**
   * 教务处官网「通知公告」栏目列表（通知取最新两条；校历栏目另见 JWC_CALENDAR_URL）。
   */
  static readonly JWC_LIST_URL: string = 'https://jwc.usx.edu.cn/';
  /** 教务处官网「校历」栏目 */
  static readonly JWC_CALENDAR_URL: string = 'https://jwc.usx.edu.cn/jxyx1/xl.htm';
  /** 教务处官网首页（绩点计算口径需从教务处文件确认，暂指向官网首页） */
  static readonly JWC_KJXF_URL: string = 'https://jwc.usx.edu.cn/';
}
