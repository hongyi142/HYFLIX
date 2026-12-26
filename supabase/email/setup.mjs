// Connects Brevo to the hosted project's sign-in emails and puts HYFLIX's own designs there.
// Changes nothing else. The key stays in .env.local and Supabase, never in the app.
// Run: node --env-file=.env.local supabase/email/setup.mjs
import { button, code, h, p, page, small } from "../functions/welcome/mail.js";

const url = "https://api.supabase.com/v1/projects/gpyibgnovezzrquymbim/config/auth";
const headers = { Authorization: `Bearer ${process.env.SUPABASE_ACCESS_TOKEN}`, "Content-Type": "application/json" };

// Supabase fills these in as it sends. The app saves lang on the account only when it is in Chinese.
const either = (en, cn) => `{{ if .Data.lang }}${cn}{{ else }}${en}{{ end }}`;
const last = either("The code works for one hour. If you didn’t ask for it, you can ignore this email.", "验证码一小时内有效。如果不是你本人操作，请忽略此邮件。");
export const mails = {
  confirmation: page(either("Enter it in HYFLIX to finish signing up.", "在 HYFLIX 中输入，即可完成注册。"), h(either("Confirm your email", "确认你的邮箱")) + p(either("Enter this code in HYFLIX to finish creating your account.", "在 HYFLIX 中输入此验证码，完成注册。")) + code("{{ .Token }}") + small(last)),
  recovery: page(either("Enter it in HYFLIX to choose a new password.", "在 HYFLIX 中输入，即可设置新密码。"), h(either("Reset your password", "重设密码")) + p(either("Enter this code in HYFLIX, then choose a new password.", "在 HYFLIX 中输入此验证码，然后设置新密码。")) + code("{{ .Token }}") + small(last + " " + either("Your password stays the same until you change it.", "在你更改之前，密码保持不变。"))),
  email_change: page(either("One press and you’re done.", "点一下即可完成。"), h(either("Confirm your new email", "确认新邮箱")) + p(either("You asked to use {{ .NewEmail }} for HYFLIX. We send this to your old and new address, and both need confirming.", "你申请将 HYFLIX 邮箱更改为 {{ .NewEmail }}。新旧两个邮箱都会收到此邮件，都需要确认。")) + button(either("Confirm", "确认"), "{{ .ConfirmationURL }}") + small(either("If you didn’t ask for this, don’t press the button, and change your password.", "如果不是你本人操作，请不要点击按钮，并尽快更改密码。"))),
};
const { BREVO_LOGIN: login, BREVO_SMTP_KEY: key, EMAIL_FROM: from } = process.env;
if (key?.startsWith("xkeysib-")) throw new Error("That is Brevo's API key. Use an SMTP key, which starts with xsmtpsib-.");
if (!key || !login?.includes("@") || !from?.includes("@")) throw new Error("Fill in BREVO_LOGIN, BREVO_SMTP_KEY and EMAIL_FROM in .env.local first.");

const want = {
  smtp_host: "smtp-relay.brevo.com",
  smtp_port: "587",
  smtp_user: login,
  smtp_admin_email: from,
  smtp_sender_name: "HYFLIX",
  // Supabase starts at 2 an hour.
  rate_limit_email_sent: "30",
  mailer_subjects_confirmation: either("{{ .Token }} is your HYFLIX code", "{{ .Token }} 是你的 HYFLIX 验证码"),
  mailer_templates_confirmation_content: mails.confirmation,
  mailer_subjects_recovery: either("{{ .Token }} is your HYFLIX password reset code", "{{ .Token }} 是你的 HYFLIX 重设密码验证码"),
  mailer_templates_recovery_content: mails.recovery,
  mailer_subjects_email_change: either("Confirm your new email for HYFLIX", "确认你的 HYFLIX 新邮箱"),
  mailer_templates_email_change_content: mails.email_change,
};

const r = await fetch(url, { method: "PATCH", headers, body: JSON.stringify({ ...want, rate_limit_email_sent: 30, smtp_pass: key }) });
const said = await r.text();
if (!r.ok) {
  console.error(`Supabase said no (${r.status}): ${said}`);
  process.exitCode = 1;
} else {
  const now = JSON.parse(await (await fetch(url, { headers })).text());
  const off = Object.keys(want).filter((k) => String(now[k]) !== want[k]);
  console.log(off.length ? `Not changed: ${off.join(", ")}` : "The emails now carry codes.");
  console.log(`Sender: ${now.smtp_admin_email} through ${now.smtp_host}, ${now.rate_limit_email_sent} an hour`);
  process.exitCode = off.length ? 1 : 0;
}
