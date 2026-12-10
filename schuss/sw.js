const C='schuss-club-v2';
const FILES=['./','index.html','manifest.json','schuss-180.png','schuss-192.png','schuss-512.png','supabase.js'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(C).then(c=>c.addAll(FILES)));self.skipWaiting()});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x.startsWith('ski-coach-app')&&x!==C).map(x=>caches.delete(x)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{
  const r=e.request;if(r.method!=='GET'||new URL(r.url).origin!==location.origin)return;
  const put=res=>{if(res&&res.ok){const cl=res.clone();caches.open(C).then(c=>c.put(r.mode==='navigate'?'./':r,cl))}return res};
  if(r.mode==='navigate'){e.respondWith(fetch(r,{cache:'no-cache'}).then(put).catch(()=>caches.match('./')));return}
  e.respondWith(caches.match(r,{ignoreSearch:true}).then(hit=>hit||fetch(r).then(put)));
});
