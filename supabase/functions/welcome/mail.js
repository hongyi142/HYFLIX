// How every HYFLIX email looks. Used by the welcome function and by email/setup.mjs.
// Email programs need tables and inline styles, and many hide pictures, so nothing depends on one.
export const PICTURES = "https://gpyibgnovezzrquymbim.supabase.co/storage/v1/object/public/email";
const SITE = "https://hyflix.netlify.app";
const FONT = "-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,'PingFang SC','Microsoft YaHei',sans-serif";

export const h = (t, big = false) => `<h1 class="${big ? "big" : "h"}" style="margin:0;font:700 ${big ? "48px/1.08" : "32px/1.15"} ${FONT};letter-spacing:${big ? "-1.4px" : "-.7px"};color:#ffffff;word-break:break-word">${t}</h1>`;
export const p = (t, top = 14) => `<p style="margin:${top}px 0 0;font:400 17px/1.5 ${FONT};color:#c9cad1">${t}</p>`;
export const small = (t) => `<p style="margin:44px auto 0;max-width:330px;font:400 12px/1.5 ${FONT};color:#9a9ba4">${t}</p>`;

/** The one thing to act on, so it is the biggest thing here. One press selects all of it. */
export const code = (t) => `<div class="code" style="margin-top:32px;padding-left:8px;font:600 60px/1.1 ${FONT};letter-spacing:8px;color:#ffffff;white-space:nowrap;-webkit-user-select:all;user-select:all">${t}</div>`;

export const button = (t, href) => `<table role="presentation" align="center" cellpadding="0" cellspacing="0" style="margin:28px auto 0"><tr><td bgcolor="#ffffff" style="border-radius:26px"><a href="${href}" style="display:inline-block;padding:14px 30px;font:600 17px/22px ${FONT};color:#0b0b0d;text-decoration:none">${t}</a></td></tr></table><div style="clear:both;font-size:0;line-height:0">&nbsp;</div>`;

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
<style>@media (max-width:480px){.big{font-size:38px!important;letter-spacing:-1px!important}.h{font-size:28px!important}.code{font-size:46px!important;letter-spacing:5px!important;padding-left:5px!important}}</style>
</head>
<body style="margin:0;padding:0;background:#08090c">
<div style="display:none;max-height:0;overflow:hidden;opacity:0">${peek}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#08090c"><tr><td align="center">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:600px">
<tr><td align="center" style="padding:36px 20px ${picture ? 30 : 44}px"><img src="${PICTURES}/logo.png" width="105" height="36" alt="HYFLIX" style="display:block;border:0;font:700 20px/36px ${FONT};color:#ffffff"></td></tr>
${picture && `<tr><td><img src="${PICTURES}/${picture}" width="600" alt="" style="display:block;width:100%;height:auto;border:0"></td></tr>`}
<tr><td align="center" style="padding:0 24px 48px;text-align:center">
${body}
</td></tr>
</table>
</td></tr></table>
</body>
</html>`;

const safe = (s) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

/** Sent once, when an account is ready. */
export function welcome(name, cn) {
  const who = safe(name.trim().slice(0, 60));
  const mail = (peek, title, line, go, also, get, why) =>
    page(peek, h(title, true) + p(line) + button(go, SITE) + `<p style="margin:36px 0 0;font:400 15px/1.55 ${FONT};color:#c9cad1">${also}<br><a href="${SITE}/download/" style="color:#ffffff;font-weight:600;text-decoration:none">${get}</a></p>` + small(why), "untamed.jpg");
  return cn
    ? {
      subject: "欢迎加入 HYFLIX",
      html: mail("去挑一部今晚看的吧。", who ? `欢迎加入<br>${who}` : "欢迎加入", "账号已注册成功，去挑一部今晚看的吧。", "开始观看", "手机、电脑和电视也能看。", "下载应用", "你收到这封邮件，是因为有人用这个邮箱注册了 HYFLIX。"),
    }
    : {
      subject: "Welcome to HYFLIX",
      html: mail("Find something for tonight.", who ? `Welcome,<br>${who}.` : "Welcome.", "Your account is ready. Find something for tonight.", "Start watching", "Also on your phone, computer and TV.", "Get the apps", "You’re getting this because someone made a HYFLIX account with this email."),
    };
}
