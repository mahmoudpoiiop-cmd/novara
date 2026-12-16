// NOVARA service worker v2026-12-16 (v43)
// - الصفحة والسكربتات دايماً بتنجلب من الشبكة مع التحقق (ETag): ما في نسخة قديمة بتضل
// - إشعارات Push (نفس السابق)
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',e=>e.waitUntil((async()=>{for(const k of await caches.keys())await caches.delete(k);await self.clients.claim()})()));
self.addEventListener('message',e=>{if(e.data==='skip'||(e.data&&e.data.t==='skip'))self.skipWaiting()});
self.addEventListener('fetch',e=>{
  const r=e.request;
  if(r.method!=='GET')return;
  const u=new URL(r.url);
  const same=u.origin===self.location.origin;
  // نفس الموقع: html/js/css/json والتنقل => اسأل السيرفر دايماً (بيرجع 304 إذا ما تغيّر) بدل كاش المتصفح
  const fresh=same&&(r.mode==='navigate'||u.pathname.endsWith('/')||/\.(html|js|css|json|webmanifest)$/i.test(u.pathname));
  e.respondWith(fetch(r,fresh?{cache:'no-cache'}:undefined).catch(()=>new Response('',{status:504})));
});
self.addEventListener('push',e=>{
  let d={};try{d=e.data.json()}catch(_){d={title:'NOVARA',body:e.data?e.data.text():''}}
  e.waitUntil((async()=>{
    const cs=await self.clients.matchAll({type:'window',includeUncontrolled:true});
    if(cs.some(c=>c.visibilityState==='visible'))return; // التطبيق مفتوح: يتولى هو التنبيه
    await self.registration.showNotification(d.title||'NOVARA',{
      body:d.body||'',icon:'icon-192.png',badge:'badge.png',
      tag:d.tag||undefined,renotify:!!d.tag,requireInteraction:!!d.call,
      vibrate:d.call?[500,250,500,250,500,250,500,250,500]:[120,60,120],
      data:{url:d.url||'./'},dir:'rtl',lang:'ar'
    });
  })());
});
self.addEventListener('notificationclick',e=>{
  e.notification.close();
  const url=(e.notification.data&&e.notification.data.url)||'./';
  e.waitUntil((async()=>{
    const cs=await self.clients.matchAll({type:'window',includeUncontrolled:true});
    for(const c of cs){if('focus' in c){await c.focus();c.postMessage({t:'nav',url});return}}
    if(self.clients.openWindow)await self.clients.openWindow('./'+url);
  })());
});
