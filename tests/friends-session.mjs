import { chromium } from 'playwright';
import assert from 'node:assert/strict';
const browser=await chromium.launch({headless:true});
const context=await browser.newContext({viewport:{width:390,height:844},serviceWorkers:'block'});
const page=await context.newPage();
const failures=[];page.on('pageerror',e=>failures.push(e.message));
const base='http://127.0.0.1:8765',api='https://rpoziaylvjhfqitfcbhm.supabase.co/functions/v1/kontorkaffe';
const headers={'Access-Control-Allow-Origin':base,'Access-Control-Allow-Headers':'content-type,authorization','Access-Control-Allow-Methods':'POST,OPTIONS'};
const originals=Array.from({length:8},(_,i)=>({id:i+1,name:'KK-00'+(i+1),active:true,credits:3,linked:false,pending:false}));
let members=[...originals],logins=0,refreshes=0,adds=0,logout=0;
await context.route(api,async route=>{
 const req=route.request();if(req.method()==='OPTIONS')return route.fulfill({status:204,headers});
 const p=req.postDataJSON();let data,status=200;
 const auth=req.headers().authorization;
 switch(p.action){
 case 'admin_login':logins++;data={access_token:'aal1-mock',mfa_required:true,factor_id:'mock-factor'};break;
 case 'admin_mfa_verify':assert.equal(auth,'Bearer aal1-mock');assert.equal(p.code,'123456');data={access_token:'aal2-initial',refresh_token:'refresh-initial',expires_in:1};break;
 case 'admin_refresh':assert.equal(p.refresh_token,'refresh-initial');refreshes++;data={access_token:'aal2-refreshed',refresh_token:'refresh-rotated',expires_in:3600};break;
 case 'admin_state':assert.equal(auth,'Bearer aal2-refreshed');data={mode:'open',unavailable:[],site_ready:true,site_origin:'https://kontorkaffe.github.io',mfa_enabled:true,card_revision:'a'.repeat(64),members,orders:[]};break;
 case 'admin_add_friend':assert.equal(auth,'Bearer aal2-refreshed');assert.equal(p.name,'Ny testven');assert.match(p.new_card_token,/^[a-f0-9]{64}$/);adds++;members=[...originals,{id:9,name:p.name,active:true,credits:3,linked:false,pending:false}];data={id:9,name:p.name,qr:'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7'};break;
 case 'admin_logout':logout++;data={ok:true};break;
 default:throw Error('unexpected '+p.action);
 }
 await route.fulfill({status,headers,contentType:'application/json',body:JSON.stringify(data)});
});
try{
 await page.goto(base+'/admin/');
 await page.locator('#loginButton').waitFor({state:'visible'});
 await page.locator('#email').fill('test@example.invalid');await page.locator('#password').fill('mock');
 await page.locator('#rememberLogin').check();await page.locator('#loginButton').click();
 await page.locator('#mfaCode').fill('123456');await page.locator('#mfaVerify').click();
 await page.locator('#dashboard').waitFor({state:'visible'});
 assert.equal(refreshes,1);assert.equal(logins,1);
 await page.reload();await page.locator('#dashboard').waitFor({state:'visible'});assert.equal(logins,1);assert.equal(refreshes,1);
 await page.locator('[data-tab=settingsPane]').click();await page.locator('[data-drift=friends]').click();await page.locator('#addFriend').click();await page.locator('#friendName').fill('Ny testven');await page.locator('#createFriend').click();
 await page.locator('#printNewFriend').waitFor({state:'visible'});await page.locator('#printArea .print-card').filter({hasText:'KK-009'}).waitFor({state:'visible'});
 assert.ok((await page.locator('#printArea').innerText()).includes('Ny testven'));assert.equal(adds,1);assert.deepEqual(members.slice(0,8),originals);
 await page.evaluate(()=>{window.print=()=>{window.printed=true;};});await page.locator('#printNewFriend').click();for(let i=0;i<40&&!(await page.evaluate(()=>window.printed===true));i++)await page.waitForTimeout(50);assert.equal(await page.evaluate(()=>window.printed===true),true);
 await page.locator('#logout').click();await page.locator('#loginButton').waitFor({state:'visible'});assert.equal(logout,1);
 await page.reload();await page.locator('#loginButton').waitFor({state:'visible'});assert.equal(await page.locator('#dashboard').isVisible(),false);assert.equal(logins,1);
 assert.deepEqual(failures,[]);console.log('PASS: MFA, refresh rotation, remembered login after reload, new friend, 8 original cards, named print preview and logout (mock API only)');
}finally{await browser.close();}
