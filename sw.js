// NOVARA service worker: بدون كاش للصفحة (تحديثات فورية) + إشعارات Push
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',e=>e.waitUntil((async()=>{for(const k of await caches.keys())await caches.delete(k);await self.clients.claim()})()));
self.addEventListener('fetch',e=>{if(e.request.method!=='GET')return;e.respondWith(fetch(e.request).catch(()=>new Response('',{status:504})))});
self.addEventListener('push',e=>{
  let d={};try{d=e.data.json()}catch(_){d={title:'NOVARA',body:e.data?e.data.text():''}}
  e.waitUntil((async()=>{
    const cs=await self.clients.matchAll({type:'window',includeUncontrolled:true});
    if(cs.some(c=>c.visibilityState==='visible'))return; // التطبيق مفتوح: يتولى هو التنبيه
    await self.registration.showNotification(d.title||'NOVARA',{
      body:d.body||'',icon:'icon-192.png',badge:'icon-192.png',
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
