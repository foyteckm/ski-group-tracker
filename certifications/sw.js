const C='certifications-v1';
const FILES=['./','index.html','manifest.json','cert-180.png','cert-192.png','cert-512.png','certifications.enc.json'];
self.addEventListener('install',e=>{e.waitUntil(caches.open(C).then(c=>c.addAll(FILES)));self.skipWaiting()});
self.addEventListener('activate',e=>{e.waitUntil(caches.keys().then(k=>Promise.all(k.filter(x=>x.startsWith('certifications-')&&x!==C).map(x=>caches.delete(x)))).then(()=>self.clients.claim()))});
self.addEventListener('fetch',e=>{
  const r=e.request;if(r.method!=='GET'||!r.url.startsWith(self.registration.scope))return;
  const put=res=>{if(res&&res.ok){const cl=res.clone();caches.open(C).then(c=>c.put(r.mode==='navigate'?'./':r,cl))}return res};
  if(r.mode==='navigate'||r.url.endsWith('certifications.enc.json')){e.respondWith(fetch(r,{cache:'no-cache'}).then(put).catch(()=>caches.match(r.mode==='navigate'?'./':r,{ignoreSearch:true})));return}
  e.respondWith(caches.match(r,{ignoreSearch:true}).then(hit=>hit||fetch(r).then(put)));
});
