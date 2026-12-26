// How every HYFLIX email looks. Used by the welcome function and by email/setup.mjs.
// Email programs need tables and inline styles, and many hide pictures, so nothing depends on one.
export const PICTURES = "https://gpyibgnovezzrquymbim.supabase.co/storage/v1/object/public/email";
const FONT = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,'PingFang SC','Microsoft YaHei',sans-serif";

export const h = (t) => `<h1 style="margin:0;font:700 30px/1.2 ${FONT};letter-spacing:-.6px;color:#ffffff">${t}</h1>`;
export const p = (t, top = 12) => `<p style="margin:${top}px 0 0;font:400 16px/1.55 ${FONT};color:#c9cad1">${t}</p>`;
export const small = (t) => `<p style="margin:28px 0 0;font:400 13px/1.55 ${FONT};color:#9a9ba4">${t}</p>`;

/** The one thing to act on, so it is the biggest thing here. One press selects all of it. */
export const code = (t) => `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin-top:28px"><tr><td align="center" bgcolor="#1b1c22" style="border-radius:18px;padding:26px 12px;font:700 38px/1.1 ${FONT};letter-spacing:6px;color:#ffffff;-webkit-user-select:all;user-select:all">${t}</td></tr></table>`;

export const button = (t, href) => `<table role="presentation" cellpadding="0" cellspacing="0" style="margin-top:28px"><tr><td bgcolor="#ffffff" style="border-radius:24px"><a href="${href}" style="display:inline-block;padding:14px 28px;font:600 16px/20px ${FONT};color:#0b0b0d;text-decoration:none">${t}</a></td></tr></table>`;

/** [peek] is the line inboxes show after the subject. */
export const page = (peek, body, picture = "") => `<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark">
<meta name="supported-color-schemes" content="dark">
<meta name="format-detection" content="telephone=no">
<title>HYFLIX</title>
</head>
<body style="margin:0;padding:0;background:#08090c">
<div style="display:none;max-height:0;overflow:hidden;opacity:0">${peek}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#08090c"><tr><td align="center" style="padding:36px 20px 48px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:480px;text-align:left">
<tr><td style="padding-bottom:32px"><img src="${PICTURES}/logo.png" width="105" height="36" alt="HYFLIX" style="display:block;border:0;font:700 20px/36px ${FONT};color:#ffffff"></td></tr>
${picture && `<tr><td style="padding-bottom:32px"><img src="${PICTURES}/${picture}" width="480" alt="" style="display:block;width:100%;height:auto;border:0;border-radius:18px"></td></tr>`}
<tr><td>
${body}
</td></tr>
</table>
</td></tr></table>
</body>
</html>`;

const safe = (s) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

/** Sent once, when an account is ready. */
export function welcome(name, cn) {
  const row = (a, b) => `<p style="margin:18px 0 0;font:400 16px/1.5 ${FONT};color:#c9cad1"><strong style="color:#ffffff;font-weight:600">${a}</strong><br>${b}</p>`;
  const who = safe(name.trim().slice(0, 60));
  return cn
    ? {
      subject: "欢迎加入 HYFLIX",
      html: page("账号已注册成功，去挑一部今晚看的吧。", h(who ? `${who}，欢迎加入` : "欢迎加入") + p("你的 HYFLIX 账号已注册成功。打开应用，去挑一部今晚看的吧。") + `<div style="height:14px"></div>` + row("找片", "用中文名、英文名或演员名字都能搜到。") + row("收藏", "点“我的片单”，想看的都放在一起。") + row("一起看", "把邀请码发给朋友，同步观看。") + small("你收到这封邮件，是因为有人用这个邮箱注册了 HYFLIX。"), "welcome.jpg"),
    }
    : {
      subject: "Welcome to HYFLIX",
      html: page("Your account is ready. Find something for tonight.", h(who ? `You’re in, ${who}` : "You’re in") + p("Your HYFLIX account is ready. Open the app and find something for tonight.") + `<div style="height:14px"></div>` + row("Search your way", "By English title, Chinese title or an actor’s name.") + row("Keep a list", "Press My List on anything you want to watch later.") + row("Watch together", "Send a friend your party code and watch in sync.") + small("You’re getting this because someone made a HYFLIX account with this email."), "welcome.jpg"),
    };
}
