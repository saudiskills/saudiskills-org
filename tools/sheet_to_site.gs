/**
 * سجل الاجتماعات والمراسلات → موقع المهارات السعودية
 * يرسل الصفوف الجديدة في تبويب «مهام الموقع» إلى قائمة «المهام والتنبيهات» في الموقع.
 *
 * الإعداد (مرة واحدة):
 *  1) Project Settings ← Script properties ← أضف خاصية باسم SS_TOKEN وقيمتها الرمز المولَّد من الموقع
 *     (بوابة الإدارة ← الصلاحيات ← قناة وكيل المراسلات ← توليد رمز جديد).
 *  2) شغّل الدالة install مرة واحدة ووافق على الأذونات. بعدها يعمل الإرسال تلقائياً كل 15 دقيقة.
 *
 * الرمز يضيف مهام فقط: لا يقرأ من الموقع ولا يعدّل ولا يحذف.
 */
const SS_URL = 'https://effqwcadqczxoruceymq.supabase.co/rest/v1/rpc/agent_push_tasks';
const SS_KEY = 'sb_publishable_ixrPCv1bpvow7GqTx-0aKw_QfCrL8P8';   // المفتاح العام للموقع (ليس سرياً)
const SS_TAB = 'مهام الموقع';

function install() {
  ScriptApp.getProjectTriggers().filter(t => t.getHandlerFunction() === 'pushTasks').forEach(t => ScriptApp.deleteTrigger(t));
  ScriptApp.newTrigger('pushTasks').timeBased().everyMinutes(15).create();
  pushTasks();
}

function pushTasks() {
  const token = PropertiesService.getScriptProperties().getProperty('SS_TOKEN');
  if (!token) throw new Error('أضف الخاصية SS_TOKEN في Script properties أولاً.');
  const sh = SpreadsheetApp.getActive().getSheetByName(SS_TAB);
  if (!sh || sh.getLastRow() < 2) return;
  const rows = sh.getRange(2, 1, sh.getLastRow() - 1, 8).getValues();
  const prio = v => /عاجل|urgent/i.test(v) ? 'urgent' : /علم|info/i.test(v) ? 'info' : 'important';
  const iso = v => v instanceof Date ? Utilities.formatDate(v, 'Asia/Riyadh', 'yyyy-MM-dd') : (/^\d{4}-\d{2}-\d{2}/.test(String(v)) ? String(v).slice(0, 10) : '');
  const tasks = [], idx = [];
  rows.forEach((r, i) => {
    const title = String(r[0] || '').trim(), st = String(r[7] || '').trim();
    if (!title || (st && st !== 'جديد')) return;                 // يُرسل فقط ما حالته «جديد» أو فارغة
    tasks.push({ title: title, need: String(r[1] || ''), src: String(r[2] || ''), due: iso(r[3]), prio: prio(String(r[4] || '')), review: String(r[6] || '') });
    idx.push(i);
  });
  if (!tasks.length) return;
  const res = UrlFetchApp.fetch(SS_URL, { method: 'post', contentType: 'application/json', muteHttpExceptions: true,
    headers: { apikey: SS_KEY }, payload: JSON.stringify({ p_token: token, p_tasks: tasks }) });
  const code = res.getResponseCode(); let body = {}; try { body = JSON.parse(res.getContentText()); } catch (e) {}
  const stamp = Utilities.formatDate(new Date(), 'Asia/Riyadh', 'yyyy-MM-dd HH:mm');
  if (code === 200 && body && !body.error) idx.forEach(i => sh.getRange(i + 2, 8).setValue('أُرسل ' + stamp));
  else idx.forEach(i => sh.getRange(i + 2, 8).setNote('تعذّر الإرسال ' + stamp + ' — ' + code + ' ' + (body && body.error ? body.error : '')));
}
