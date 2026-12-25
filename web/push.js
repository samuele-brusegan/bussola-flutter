// Keep the site's opt-in when moving from PHP to Flutter on the same origin.
(() => {
  const marker = 'bussola_push_opt_in';
  const legacyKeys=['monitored_stops','notification_delay_threshold','notifications_enabled','alert_preferences','favorite_routes','favorite_stops','recent_stops','active_journey','route_origin','route_destination','route_optimize','home_tutorial_seen','cookie_consent_accepted'];
  const migrated='bussola_flutter_imported';
  try {
    if (!localStorage.getItem(migrated)) for (const key of legacyKeys) {
      const value = localStorage.getItem(key);
      if (value !== null && localStorage.getItem('flutter.'+key) === null) {
        localStorage.setItem('flutter.'+key, JSON.stringify(value));
      }
    }
    localStorage.setItem(migrated,'1');
  } catch (_) {}
  window.bussolaClearPush = async () => {
    for(const key of [...legacyKeys,'ride_alert']) localStorage.removeItem(key);
    try {
      await window.bussolaSyncPush(JSON.stringify({stops:[],alarms:[],threshold:5}));
    } finally {
      const reg=await navigator.serviceWorker?.getRegistration();
      const sub=await reg?.pushManager?.getSubscription();
      if(sub) await sub.unsubscribe();
      localStorage.removeItem(marker);
    }
    return true;
  };
  window.bussolaRequestPush = async () => {
    if (!window.Notification || !navigator.serviceWorker || !window.PushManager) return false;
    if (await Notification.requestPermission() !== 'granted') return false;
    localStorage.setItem(marker,'1');
    return true;
  };
  window.bussolaSyncPush = async raw => {
    if (!localStorage.getItem(marker) || !navigator.serviceWorker) return false;
    const data = JSON.parse(raw);
    data.stops=data.stops.map(s=>({
      id:String(s.id),name:String(s.name||s.id),
      ...(s.routes?.length ? {routes:s.routes} : {})
    }));
    let ride;
    try { ride=JSON.parse(localStorage.getItem('ride_alert')); } catch (_) {}
    data.ride ??= ride?.expires > Date.now()/1000 ? ride : null;
    if (data.ride?.expires <= Date.now()/1000) data.ride=null;
    const active = data.stops.length || data.ride || data.alarms.length;
    await navigator.serviceWorker.register('./sw.js');
    const registration = await navigator.serviceWorker.ready;
    let sub = await registration.pushManager.getSubscription();
    if (active && window.Notification?.permission !== 'granted') return false;
    if (active && !sub) {
      const response = await fetch('/api/web-push',{cache:'no-store'});
      if (!response.ok) throw Error('push key');
      const {key} = await response.json();
      const bytes = atob(key.replace(/-/g,'+').replace(/_/g,'/'));
      sub = await registration.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:Uint8Array.from(bytes,c=>c.charCodeAt(0))});
    }
    if (sub) {
      const result = await fetch('/api/web-push',{method:'POST',keepalive:true,
        headers:{'Content-Type':'application/json','X-Bussola-Push':'1'},
        body:JSON.stringify({...data,subscription:sub.toJSON()})});
      const status=await result.json();
      if (!result.ok || !status.ok || (data.alarms.length && !status.alarms)) throw Error('push sync');
      if (!active) await sub.unsubscribe();
    }
    return Boolean(active);
  };
})();
