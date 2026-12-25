self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('push', event => {
  let data;
  try { data = event.data?.json() || {}; } catch (_) { data = {body:event.data.text()}; }
  event.waitUntil(self.registration.showNotification(data.title || 'Bussolà',{
    body:data.body || '', icon:'icons/Icon-192.png', badge:'favicon.png',
    tag:data.tag, data:data.url || self.registration.scope
  }));
});
self.addEventListener('notificationclick', event => {
  event.notification.close();
  const url = new URL(event.notification.data,self.registration.scope);
  const target = new URL(self.registration.scope);
  if (url.origin === location.origin && url.pathname !== '/') target.searchParams.set('open',url.pathname+url.search);
  event.waitUntil(self.clients.openWindow(target.href));
});
