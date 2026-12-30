/// The app in Simplified Chinese. English text is the key, so the code reads
/// normally and T, Btn, Tap and friends look the Chinese up as they draw.
/// Text with a name or number in it is written in both with [tx].
library;

import 'package:flutter/widgets.dart';

final chinese = ValueNotifier(false);
bool get zh => chinese.value;

String tx(String en, String cn) => zh ? cn : en;

/// Pass [on] from a build method, so the widget redraws when the language changes.
String tr(String s, [BuildContext? on]) {
  if (on != null) Localizations.maybeLocaleOf(on);
  return zh ? words[s] ?? s : s;
}

const words = {
  // Getting around
  'Home': '首页', 'Movies': '电影', 'Shows': '剧集', 'Anime': '动漫', 'Library': '片库', 'Browse': '浏览', 'Parties': '一起看', 'Search': '搜索', 'Settings': '设置',
  'HYFLIX home': 'HYFLIX 首页', 'Your account and settings': '你的账号和设置', 'Back': '返回', 'Close': '关闭', 'Undo': '撤销', 'Cancel': '取消', 'Done': '完成', 'Edit': '编辑', 'Clear': '清除',
  'Previous': '上一个', 'Next': '下一个', 'Loading': '加载中', 'Show more': '显示更多', 'Couldn’t load more. Try again': '加载失败，请重试', 'Try again': '重试',
  'Can’t load titles': '无法加载内容', 'Check your internet connection, then try again.': '请检查网络连接，然后重试。',

  // Titles
  'Play': '播放', 'Resume': '继续播放', 'Pause': '暂停', 'Details': '详情', 'My List': '我的片单', 'Add to My List': '加入我的片单', 'Remove from My List': '从我的片单移除', 'Watch together': '一起看', 'Party': '一起看',
  'Download': '下载', 'Downloads': '下载', 'In Downloads': '已在下载中', 'Episodes': '剧集列表', 'Cast': '演员', 'More Like This': '更多类似内容', 'Director': '导演', 'Starring': '主演', 'Created by': '主创', 'Country': '国家/地区', 'Watched': '已看完',
  'Movie': '电影', 'Show': '剧集', 'Donghua': '国漫', 'Variety': '综艺', 'No episodes are out yet.': '暂无已播出的剧集。', 
  'Continue Watching': '继续观看', 'New Movies': '新片上线', 'New Episodes': '最新更新', 'Top 10 This Week': '本周十大热门', 'Top Trending Series': '热门剧集', 'Top Trending Chinese Series': '热门国产剧', 'Top Trending Korean Series': '热门韩剧', 'Top Trending Chinese Animation': '热门国漫', 'Top Trending Hong Kong Series': '热门港剧', 'Popular Right Now': '正在热播', 'New and trending': '最新热门',
  'New This Week': '本周更新', 'No new episodes on this day.': '这一天没有更新。', 'New movie': '新片', 'Popular this week': '本周热门',
  'Top Movies This Week': '本周热门电影', 'Top Shows This Week': '本周热门剧集', 'Top Anime This Week': '本周热门动漫',
  'Popular': '热门', 'Newest': '最新', 'Top rated': '高分', 

  // Days
  'Added to My List. Choose a folder?': '已加入我的片单。要放进文件夹吗？', 'Everything you saved is in a folder.': '收藏的内容都已放进文件夹。',
  'Folders': '文件夹', 'New folder': '新建文件夹', 'Folder name': '文件夹名称', 'Delete folder': '删除文件夹', 'Add to folder': '加入文件夹', 'Edit folder': '编辑文件夹', 'Choose what goes in it': '选择要放入的内容', 'Nothing in this folder yet. Press Edit to choose titles.': '文件夹还是空的。点击编辑来选择内容。',
  'Saved': '已收藏', 'Later': '之后',
  'today': '今天', 'yesterday': '昨天', 'tomorrow': '明天', 'Today': '今天', 'Tomorrow': '明天',
  'Monday': '周一', 'Tuesday': '周二', 'Wednesday': '周三', 'Thursday': '周四', 'Friday': '周五', 'Saturday': '周六', 'Sunday': '周日',

  // Genres and regions
  'All': '全部', 'Drama': '剧情', 'Comedy': '喜剧', 'Romance': '爱情', 'Action': '动作', 'Thriller': '惊悚', 'Crime': '犯罪', 'Mystery': '悬疑', 'Horror': '恐怖', 'Sci-Fi': '科幻', 'Fantasy': '奇幻',
  'Documentary': '纪录片', 'War': '战争', 'Family': '家庭', 'Adventure': '冒险', 'History': '历史', 'Historical': '历史', 'Youth': '青春', 'Animation': '动画', 'Music': '音乐', 'Kids': '儿童', 'News': '新闻', 'Reality': '真人秀', 'Soap': '肥皂剧', 'Talk': '脱口秀',
  'Chinese': '国产', 'Korean': '韩国', 'Western': '欧美', 'Japanese': '日本',
  'Mainland China': '中国大陆', 'United States': '美国', 'Hong Kong': '香港', 'Taiwan': '台湾', 'Japan': '日本', 'South Korea': '韩国', 'United Kingdom': '英国', 'France': '法国', 'Germany': '德国', 'Italy': '意大利', 'Spain': '西班牙', 'India': '印度', 'Thailand': '泰国', 'Russia': '俄罗斯',
  'Earlier': '更早',

  // Search
  'Titles, people': '片名、人物', 'Recent': '最近搜索', 'All categories': '全部分类', 'Top result': '最佳匹配', 'Also matching': '其他匹配', 'More results': '更多结果', 'No other titles match.': '没有其他匹配的内容。',
  'Check the spelling, or try the original title.': '请检查拼写，或试试原名。', 'Clear filters': '清除筛选', 'Genre': '类型', 'Region': '地区', 'Year': '年份', 'All genres': '全部类型', 'All regions': '全部地区', 'Any year': '全部年份',
  'Nothing matches these filters': '没有符合筛选条件的内容', 'Remove one to see more titles.': '减少一个条件，就能看到更多内容。',

  // Library
  'Your library starts here': '你的片库从这里开始', 'Movies and shows you save, download or watch will appear here.': '你收藏、下载或看过的内容都会出现在这里。', 'Find something to watch': '去找片看',
  'View as grid': '以网格显示', 'View as list': '以列表显示', 'Your list is empty': '片单还是空的', 'Press My List on any movie or show and it’ll wait here for you.': '在任意影片或剧集上点“我的片单”，就会收藏到这里。',
  'Nothing watched yet': '还没有观看记录', 'What you watch appears here, so you can pick up where you left off.': '看过的内容会出现在这里，方便你接着看。', 'No downloads yet': '还没有下载', 'Download a movie or episode to watch it without internet.': '下载影片或剧集，没有网络也能看。', 'Find something to download': '去找内容下载',
  'Nothing of this type in My List.': '我的片单里没有这类内容。', 'More episodes': '更多剧集', 'Select episodes': '选择剧集', 'Select titles': '选择内容', 'Select all': '全选', 'Select none': '取消全选', 'Clear history': '清空记录', 'Remove': '移除', 'Delete': '删除', 'History cleared': '观看记录已清空',
  'Next in line': '等待下载', 'Checking the file is complete': '正在检查文件是否完整', 'Checking': '检查中',

  // Signing in
  'Sign in': '登录', 'Create account': '注册账号', 'Create your account': '创建你的账号', 'Welcome back': '欢迎回来', 'Try again, or': '请重试，或', 'reset your password': '重设密码', 'This email already has an account.': '这个邮箱已经注册过了。', 'Sign in instead': '直接登录',
  'Your name': '你的名字', 'Email': '邮箱', 'Password': '密码', 'At least 8 characters': '至少 8 个字符', 'Forgot password?': '忘记密码？', 'Creating your account…': '正在创建账号…', 'Signing in…': '正在登录…', 'or': '或', 'Continue with Google': '使用 Google 继续',
  'Reset your password': '重设密码', 'Enter your email and we’ll send you a code to choose a new one.': '输入邮箱，我们会发送验证码让你设置新密码。', 'Sending…': '正在发送…', 'Send code': '发送验证码', 'Code': '验证码', 'Confirm': '确认', 'Save and sign in': '保存并登录', 'Enter the code from the email.': '请输入邮件中的验证码。', 'Check your email': '请查看邮箱', 'Sent again': '已重新发送', 'Send it again': '重新发送',
  'Your account is ready. Find something for tonight.': '账号已准备好，去挑一部今晚看的吧。', 'Start watching': '开始观看', 'Hide': '隐藏', 'Hide password': '隐藏密码', 'Show password': '显示密码',
  'Enter the name you want others to see.': '请输入想让别人看到的名字。', 'Enter your email.': '请输入邮箱。', 'This email doesn’t look complete.': '邮箱地址似乎不完整。', 'Enter your password.': '请输入密码。', 'Use at least 8 characters.': '密码至少需要 8 个字符。', 'That email and password don’t match.': '邮箱或密码不正确。',
  'Can’t connect. Check your internet connection, then try again.': '无法连接，请检查网络后重试。', 'That code is wrong or has expired.': '验证码错误或已过期。', 'Choose a harder password to guess.': '请换一个更难猜的密码。', 'Choose a password you haven’t used here.': '请使用与当前不同的密码。', 'Too many tries just now. Wait a while, then try again.': '尝试次数过多，请稍后再试。', 'We can’t send email to this address yet.': '暂时无法向这个邮箱发送邮件。', 'Something went wrong. Try again.': '出了点问题，请重试。', 'That password isn’t right.': '密码不正确。',

  // Joining, Google, deleting
  'Copy invite': '复制邀请', 'Joining…': '正在加入…', 'Couldn’t open your browser.': '无法打开浏览器。', 'Google sign-in isn’t ready yet.': 'Google 登录暂未开放。', 'Google sign-in was cancelled.': '已取消 Google 登录。', 'Delete account': '删除账号', 'Delete your account': '删除你的账号', 'Deleting…': '正在删除…', 'Removes your account and everything saved with it.': '删除你的账号以及其中保存的所有内容。', 'That isn’t the email of this account.': '这不是此账号的邮箱。', 'Type your email to confirm': '输入邮箱以确认', 'Type your email.': '请输入你的邮箱。', 'Your account is deleted': '你的账号已删除', 'Your library, settings and downloads on this device are deleted for good. This can’t be undone.': '你的片库、设置和此设备上的下载将被永久删除，无法恢复。',

  // Watch party
  'Got a code from a friend? Enter it here.': '有朋友发来的邀请码？在这里输入。', 'Party code': '邀请码', 'Join': '加入', 'Or start your own': '或者自己发起', 'Codes have 8 letters and numbers.': '邀请码由 8 位字母和数字组成。', 'No party has this code. It may have ended.': '找不到这个邀请码，房间可能已经结束。', 'You’re already in a party. Leave it first.': '你已经在一个房间里了，请先退出。',
  'You': '你', 'Copied': '已复制', 'Just you so far. Friends appear here as they join.': '目前只有你。朋友加入后会显示在这里。', 'Friends can still join after you start.': '开始后朋友仍然可以加入。',
  'Join party': '加入房间', 'Not now': '暂不', 'Browse while you wait': '边等边逛', 'Leave party': '退出房间',
  'Keep watching': '继续观看', 'Go home': '返回首页', 'Just you so far': '目前只有你', 'Return': '返回',
  'Watch party': '一起看', 'Invite': '邀请', 'End': '结束', 'Leave': '退出', 'Invite someone': '邀请朋友', 'They can join now and catch up to you.': '他们现在就能加入，并跟上你的进度。', 'End the party?': '要结束一起看吗？', 'End party': '结束', 'Friends appear here as they join.': '朋友加入后会显示在这里。',
  'Message the party': '给大家发消息', 'Message': '发消息', 'Send': '发送', 

  // Player
  'Intro ends here': '片头到此结束', 'Saved for this show': '已为本剧保存', 'Adjust': '调整', 'Adjust intro': '调整片头', 'Used for every episode': '用于每一集', 'Intro starts': '片头开始', 'Intro ends': '片头结束',
  'Trailer': '预告片', 'Close trailer': '关闭预告片', 'This trailer can’t play here': '这个预告片无法在这里播放', 'Open YouTube': '打开 YouTube',
  'Skip intro': '跳过片头', 'Back 10 seconds': '后退 10 秒', 'Forward 10 seconds': '前进 10 秒', 'Position': '播放进度', 'Mute': '静音', 'Unmute': '取消静音', 'Volume': '音量', 'Full screen': '全屏', 'Leave full screen': '退出全屏',
  'Subtitles': '字幕', 'Quality': '画质', 'Speed': '速度', 'Audio': '音频', 'Subtitle size': '字幕大小', 'Timing': '时间调整', 'Show subtitles earlier': '字幕提前', 'Show subtitles later': '字幕延后', 'In sync': '已同步',
  'Can’t switch the audio right now': '暂时无法切换音频',
  'Off': '关闭', 'English': '英文', '简体中文': '简体中文', 'Both': '双语', 'English and Chinese': '英文和中文', 'Original': '原声', 'English dub': '英文配音', 'Auto': '自动', 

  'Cover built-in subtitles': '遮盖内嵌字幕', 'Adds a black box, remembered for this show': '添加黑色遮盖框，并为本剧记住设置', 'Move or resize the box': '移动或调整遮盖框', 'Drag the box over the old subtitles': '把遮盖框拖到原字幕上', 'Darkness': '深浅', 'Darkness of the box': '遮盖框深浅', 'Resize the box': '调整遮盖框大小', 'Cover box. Arrow keys move it. Shift and arrow keys resize it.': '遮盖框。方向键移动，Shift 加方向键调整大小。',
  'Playing now': '正在播放', 'Play now': '立即播放', 'Watch credits': '看片尾', 'This movie won’t play right now': '这部电影暂时无法播放', 'This episode won’t play right now': '这一集暂时无法播放',

  // Settings
  'Add-ons': '扩展', 'Extras from other services. HYFLIX works the same without them.': '来自其他服务的扩展内容。不开启也不影响 HYFLIX 的使用。',
  'Danmu': '弹幕', 'Danmu size': '弹幕大小', 'Danmu opacity': '弹幕不透明度', 'Shows viewers’ comments flying over the video. Best for Chinese shows, and not every video has them.': '在画面上显示观众的弹幕。国产剧集最多，并非每个视频都有。',
  'Looking for danmu…': '正在查找弹幕…', 'No danmu for this video': '此视频没有弹幕', 'Can’t load comments. Press to try again': '弹幕加载失败，按此重试',
  'Adds a row of new Chinese animation to Home, with the most followed first.': '在首页添加一行国漫新番，最受关注的排在最前。',
  'New Chinese Animation': '国漫新番',
  'Filters': '筛选', 'Modern': '简洁', 'Advanced': '高级', 'Choose how you filter Movies, Shows and Anime.': '选择电影、剧集和动漫页面的筛选方式。', 'One row of popular categories.': '一行常用分类。', 'Separate rows for genre, region and year that you can combine.': '类型、地区和年份各占一行，可以组合使用。',
  'Account': '账号', 'Playback': '播放', 'Language': '语言', 'Small': '小', 'Medium': '中', 'Large': '大', 'Save': '保存', 'Change': '更改', 'Not available yet': '暂未开放',
  'Enter a name.': '请输入名字。', 'Name saved': '名字已保存', 'Enter your password to change your email.': '更改邮箱需要输入密码。', 'Open the links we sent to both addresses to finish': '请打开发送到新旧两个邮箱的链接来完成更改', 'Enter your current password.': '请输入当前密码。', 'Use at least 8 characters for the new one.': '新密码至少需要 8 个字符。', 'Password changed': '密码已更改',
  'Paste your TorBox key.': '请粘贴你的 TorBox 密钥。', 'TorBox connected': 'TorBox 已连接', 
  'Change photo': '更换头像', 'Change your name': '更改名字', 'Name': '名称', 'Change name': '更改名字', 'Change your email': '更改邮箱', 'New email': '新邮箱', 'Your password': '你的密码', 'Change email': '更改邮箱', 'Change your password': '更改密码', 'Current password': '当前密码', 'New password': '新密码', 'Change password': '更改密码',
  'Join a friend’s party': '加入朋友的房间', 'Sign out': '退出登录', 'Titles and pictures come from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB.': '影片信息和图片来自 TMDB。本产品使用 TMDB API，但未获得 TMDB 的认可或认证。',
  'Video quality': '视频画质', 'Auto picks the best your connection can hold.': '自动选择当前网络能承受的最佳画质。', 'Used when a show has both.': '两种音轨都有时使用。', 'Play the next episode': '自动播放下一集', 'Starts by itself when an episode ends.': '一集结束后自动开始下一集。', 'Skip intros': '跳过片头', 'Jumps past them without asking.': '无需询问，直接跳过。',
  'Changes menus and show titles. Subtitles and audio have their own settings.': '更改菜单和片名的语言。字幕和音频有单独的设置。', 'Subtitle preview': '字幕预览', 'Size': '大小', 'Colour': '颜色', 'White': '白色', 'Yellow': '黄色', 'Dark background': '深色背景', 'Easier to read over bright scenes.': '在明亮画面上更容易看清。',
  'Starts every show with a black box over subtitles in the video. The player remembers your changes for each show.': '每部剧开始时都用黑色遮盖框盖住画面内嵌的字幕。播放器会分别记住每部剧的调整。',

  'See downloads': '查看下载', 'Download quality': '下载画质', '720p uses about half the space of 1080p.': '720p 占用的空间约为 1080p 的一半。', 'Download on Wi-Fi only': '仅在 Wi-Fi 下下载', 'Waits instead of using mobile data.': '没有 Wi-Fi 时等待，不使用移动数据。', 'Save to': '保存到', 'Videos, HYFLIX': '视频，HYFLIX', 'Change download folder': '更改下载文件夹', 'Remove watched episodes': '删除已看完的剧集', 'Deletes each download a day after you finish it.': '看完一天后自动删除下载。',
  'Address': '地址', 'Checking…': '正在检查…', 
  'Torrents': '种子', 'Stream torrents': '播放种子', 'Direct': '直连', 'Direct shows your internet address to others sharing the same file. TorBox keeps it hidden from them.': '直连会让共享同一文件的其他人看到你的网络地址。TorBox 会对他们隐藏你的地址。',
  'Add your TorBox key': '添加 TorBox 密钥', 'Key': '密钥', 'Your key is saved to your account.': '密钥已保存到你的账号。', 'Replace': '更换', 'Replace TorBox key': '更换 TorBox 密钥', 'Connect TorBox': '连接 TorBox', 'Needs a key from your TorBox account.': '需要你 TorBox 账号中的密钥。', 'Add key': '添加密钥',
  // Sources
  'Sources': '来源',
  'Chinese VOD': '中文点播', 'Finding sources…': '正在查找来源…',
  'Choose where videos come from. If the first one has nothing, the next one is tried.': '选择优先从哪里找视频。前一个没有时，会自动尝试下一个。',
  'Default source': '默认来源', 'Automatic': '自动', 'Video sites': '视频网站',
  'Video sites for Chinese titles, torrents for other titles.': '国产内容优先用视频网站，其他内容优先用种子。',
  'Torrents first, then the video sites.': '先找种子，没有再用视频网站。',
  'Torrents are off, so the video sites are used. Turn on Stream torrents below.': '种子功能已关闭，将使用视频网站。可在下方开启“播放种子”。',
  'The video sites first, then torrents.': '先用视频网站，没有再用种子。',
  'Only the video sites are used, because torrents are off.': '种子功能已关闭，只会使用视频网站。',
  'Video sites only, because torrents are off.': '种子功能已关闭，这里只使用视频网站。',
  'Used for magnet links, torrent files and the torrent add-ons.': '用于磁力链接、种子文件和内置种子源。',
  'Used for magnet links.': '用于磁力链接。',
  'Used for magnet links and the torrent add-ons.': '用于磁力链接和内置种子源。',
  'Direct needs the HYFLIX app. Only the video sites are used here.': '直连需要在 HYFLIX 应用中使用。这里只会使用视频网站。',
  'Only the video sites are used here, because Direct needs the HYFLIX app.': '直连需要在 HYFLIX 应用中使用，因此这里只会使用视频网站。',
  'Video sites only, because Direct needs the HYFLIX app.': '直连需要在 HYFLIX 应用中使用，这里只使用视频网站。',
  'Direct isn’t available in a browser. Choose TorBox to stream torrents here.': '浏览器不支持直连种子，请选择 TorBox 播放种子。',
  'Preferred video site': '首选视频网站', 'Asked first.': '会优先查询。', 'Any': '不限', 'Preferred': '首选',
  'All video sites are off. Torrents are used if they are on.': '所有视频网站都已关闭。若种子已开启，则只用种子。',
  'Luxury': '豪华资源', 'Jisu': '极速资源', 'Liangzi': '量子资源', 'Liangzi 2': '量子采集', 'Feifan': '非凡资源', 'Guangsu': '光速资源', 'Hongniu': '红牛资源', 'Zuida': '最大资源', 'Jinying': '金鹰资源', 'BaoFeng': '暴风资源', 'BDZY': '百度资源', 'Maoyan': '猫眼资源', 'Wujin': '无尽资源',
  // Choosing a video
  'Choosing the best source': '正在选择最佳来源', 'Videos': '视频', 'Video': '视频', 'Paste a full link, starting with https://': '请粘贴完整链接，以 https:// 开头', 'Change video': '更换视频', 'Choose a file': '选择文件', 'Link': '链接', 'Play link': '播放链接', 'HYFLIX couldn’t find a video for this. Try again later, or add your own in Sources.': 'HYFLIX 没有找到可播放的视频。请稍后重试，或在“来源”中添加自己的视频。', 'Choose a video for this movie': '为这部电影选择视频', 'Choose a video for this episode': '为这一集选择视频',
  // Torrents, TorBox and downloads
  'Play a file on this device, a direct link, a magnet link or a torrent file.': '播放本设备上的文件、直接链接、磁力链接或种子文件。',
  'Play a file on this device, a direct link or a magnet link.': '播放本设备上的文件、直接链接或磁力链接。',
  'Download from a direct link, a magnet link or a torrent file.': '从直接链接、磁力链接或种子文件下载。',
  'Choose a torrent file': '选择种子文件',
  'Download link': '下载链接',
  'Which file is this movie?': '哪个文件是这部电影？',
  'Which file is this episode?': '哪个文件是这一集？',
  'Asking TorBox for this video': '正在向 TorBox 获取视频',
  'Looking for people sharing this': '正在寻找分享此文件的人',
  'This torrent can’t be opened.': '无法打开这个种子。',
  'Torrents are off. Turn them on in Settings, Sources.': '种子功能已关闭，请在“设置 - 来源”中开启。',
  'This magnet link isn’t complete.': '磁力链接不完整。',
  'TorBox is getting this file ready': 'TorBox 正在准备文件',
  'Starting': '正在开始',
  'Stopped. Try again.': '已停止，请重试。',
  'The file is missing. Try again.': '文件不见了，请重试。',
  'Choose the right file in the player first.': '请先在播放器中选择正确的文件。',
  'Connect to Wi-Fi, then try again.': '请连接 Wi-Fi 后重试。',
  'Couldn’t save the file. Check that there is enough space.': '无法保存文件，请检查剩余空间。',
  'The connection dropped. Try again.': '连接中断，请重试。',
  'This link no longer works.': '这个链接已失效。',
  'The server didn’t send the video. Try again later.': '服务器没有返回视频，请稍后重试。',
  'This link opens a web page, not a video.': '这个链接打开的是网页，不是视频。',
  'This is a live stream, so it can’t be downloaded.': '这是直播，无法下载。',
  'This video is protected, so it can’t be downloaded.': '这个视频受保护，无法下载。',
  'There is no video in this torrent.': '这个种子里没有视频。',
  'This isn’t a torrent file.': '这不是种子文件。',
  'Torrents can’t start on this device.': '此设备无法使用种子功能。',
  'Nobody is sharing this torrent right now.': '目前没有人分享这个种子。',
  'This torrent is already playing.': '这个种子正在播放。',
  'Add your TorBox key in Settings, Sources.': '请在“设置 - 来源”中添加 TorBox 密钥。',
  'TorBox didn’t accept your key.': 'TorBox 不接受你的密钥。',
  'TorBox is busy. Wait a minute, then try again.': 'TorBox 正忙，请稍等一分钟再试。',
  'TorBox couldn’t open this torrent.': 'TorBox 无法打开这个种子。',
  'Can’t reach TorBox. Try again.': '无法连接 TorBox，请重试。',
  'TorBox is still getting this torrent. Try again in a few minutes.': 'TorBox 仍在获取这个种子，请几分钟后重试。',
  'Your internet can’t reach this TorBox server. Change the server in TorBox’s settings, or try another network.': '你的网络无法连接这个 TorBox 服务器。请在 TorBox 设置中更换服务器，或换个网络再试。',
  'TorBox needs a paid plan for this.': 'TorBox 需要付费套餐才能使用此功能。',
  'Inside HYFLIX': 'HYFLIX 内部',
  'Save here': '保存到这里', 'Download folder changed': '下载文件夹已更改', 'New downloads go there. The ones you have stay where they are.': '新的下载会保存到那里，已有的下载保持不变。',
  'HYFLIX can’t save there. Choose another folder.': 'HYFLIX 无法保存到那里，请选择其他文件夹。', 'The folder is missing. Connect its drive, then open HYFLIX again.': '找不到文件夹。请连接对应的硬盘，然后重新打开 HYFLIX。',
  'This browser can’t play this kind of video. The HYFLIX app can.': '此浏览器无法播放这种视频，HYFLIX 应用可以播放。',
  'HYFLIX app': 'HYFLIX 应用', 'For downloads and offline viewing.': '用于下载和离线观看。', 'Get the app': '获取应用',
  'Play a file on this device or a direct link.': '播放此设备上的文件或直链。', 'In a browser, links have to start with https://': '在浏览器中，链接必须以 https:// 开头。',
  'Direct torrents only work in the HYFLIX app. Choose TorBox to play torrents here.': '直连种子只能在 HYFLIX 应用中使用。在浏览器中请使用 TorBox 播放种子。',
  'Torrent files only work in the HYFLIX app. Paste a magnet link instead.': '种子文件只能在 HYFLIX 应用中使用。请改用磁力链接。',
  'Movies and shows you save or watch will appear here.': '你收藏或观看的影视会显示在这里。',
  // Updates
  'The newest version, with fixes and improvements.': '最新版本，包含修复和改进。', 'Remind me later': '稍后提醒我', 'Keep browsing. It downloads in the background.': '你可以继续浏览，下载会在后台进行。',
  'Download paused': '下载已暂停', 'Check your connection, then carry on from here.': '请检查网络，然后从这里继续。', 'Carry on': '继续', 'Cancel download': '取消下载', 'Ready when you are': '准备好了',
  'HYFLIX closes, updates and opens again.': 'HYFLIX 会关闭、更新，然后重新打开。', 'HYFLIX closes. Then drag the new one into Applications.': 'HYFLIX 会关闭。然后把新版拖到“应用程序”。', 'Android asks you to confirm. You stay signed in.': '安卓系统会请你确认，你会保持登录。',
  'Restart now': '立即重启', 'Open': '打开', 'Install': '安装', 'Couldn’t start the update. Try again.': '无法开始更新，请重试。', 'The file didn’t arrive in one piece. Try again.': '文件不完整，请重试。',
  'HYFLIX can’t change its own folder. Move the folder to Documents, then try again.': 'HYFLIX 无法更改自己的文件夹。请把文件夹移到“文档”，然后重试。',
  'Style and timing': '样式和时间', 'Original audio': '原声音轨', 'Found online': '网上找到', 'Shown together': '同时显示', 'Looking for more…': '正在查找更多…', 'Looking for subtitles…': '正在查找字幕…', 'No subtitles for this video': '此视频没有字幕',
  'Add a file or link': '添加文件或链接', 'File on this device': '本设备上的文件', 'On this device': '在本设备上', 'Downloaded': '已下载', 'Next episode': '下一集', 'Whole season': '整季', 'All episodes': '全部剧集', 'Choose episodes': '选择剧集', 'This torrent doesn’t have this episode.': '这个种子里没有这一集。', 'Torrent': '种子',
  'In this video': '视频自带', 'Can’t look online right now': '暂时无法上网查找',
};
