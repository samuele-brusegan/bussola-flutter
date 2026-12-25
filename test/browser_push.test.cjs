const {test}=require('node:test');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {runInNewContext}=require('node:vm');

test('migration, consent, subscription, alarm-only updates and cancellation',async()=>{
 const store=new Map([['favorite_stops','[{"id":"12"}]']]);
 const localStorage={getItem:k=>store.get(k)??null,setItem:(k,v)=>store.set(k,v),removeItem:k=>store.delete(k)};
 let subscribed=false;
 const sub={toJSON:()=>({endpoint:'test'}),unsubscribe:async()=>{subscribed=false;}};
 const registration={pushManager:{getSubscription:async()=>subscribed?sub:null,subscribe:async()=>{subscribed=true;return sub;}}};
 const serviceWorker={register:async()=>registration,ready:Promise.resolve(registration),getRegistration:async()=>registration};
 const requests=[];
 const Notification={permission:'granted',requestPermission:async()=>'granted'};
 const window={Notification,PushManager:{}};
 const env={window,Notification,localStorage,navigator:{serviceWorker},atob,fetch:async(url,options)=>{
 assert.equal(url,'/api/web-push');
 if(!options.body)return {ok:true,json:async()=>({key:'AAAA'})};
 requests.push(JSON.parse(options.body));return {ok:true,json:async()=>({ok:true,alarms:true})};
 }};
 runInNewContext(readFileSync('web/push.js','utf8'),env);
 assert.equal(JSON.parse(store.get('flutter.favorite_stops')),store.get('favorite_stops'));
 const input=JSON.stringify({stops:[],alarms:[{at:1900000000,weekly:true}],threshold:5});
 assert.equal(await window.bussolaSyncPush(input),false);
 assert.equal(await window.bussolaRequestPush(),true);
 assert.equal(await window.bussolaSyncPush(input),true);
 assert.deepEqual(requests[0].alarms,JSON.parse(input).alarms);
 await window.bussolaClearPush();
 assert.equal(subscribed,false);
 assert.deepEqual(requests[1].alarms,[]);
 assert.equal(store.has('favorite_stops'),false);
});
test('service worker shows push while no pages are open and routes taps to the same origin',async()=>{
 const listeners={};let visible,opened;
 const self={registration:{scope:'https://example.test/',showNotification:async(title,opts)=>{visible={title,...opts};}},clients:{openWindow:async url=>{opened=url;}},addEventListener:(name,cb)=>listeners[name]=cb};
 runInNewContext(readFileSync('web/sw.js','utf8'),{self,location:{origin:'https://example.test'},URL});
 let result;
 const waitUntil=p=>{result=p;};
 listeners.push({data:{json:()=>({title:'2',body:'Mestre',url:'/aut/stops/stop?id=12'})},waitUntil});await result;
 assert.equal(visible.body,'Mestre');
 listeners.notificationclick({notification:{...visible,close(){}},waitUntil});await result;
 assert.equal(new URL(opened).searchParams.get('open'),'/aut/stops/stop?id=12');
 listeners.notificationclick({notification:{data:'https://elsewhere.test/',close(){}},waitUntil});await result;
 assert.equal(opened,self.registration.scope);
});
