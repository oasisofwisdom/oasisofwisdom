"""Test the installed PWA UI using synthetic account data, never production records."""
import json, subprocess, time
from pathlib import Path
from playwright.sync_api import sync_playwright
root=Path(__file__).resolve().parents[1]
server=subprocess.Popen(['python','-m','http.server','8769','--bind','127.0.0.1'],cwd=root,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
fixture="""window.supabase={createClient(){const profile={full_name:'Fixture Member',phone:'08000000000',email:'fixture@example.invalid'};const home={profile,units:[{unit_slug:'media',title:'Media',status:'active',role_label:'Member'}],leader_units:[],registrations:[],saved:[],changes:[],care:[]};return {auth:{getSession:async()=>({data:{session:{user:{id:'fixture-user'},access_token:'fixture-token'}}}),mfa:{getAuthenticatorAssuranceLevel:async()=>({data:{currentLevel:'aal1',nextLevel:'aal1'}})},onAuthStateChange(){}},rpc:async(name,args)=>{let value=null;switch(name){case 'oasis_operations':value=args.action==='account'?{account:{display_name:'Fixture Member',state:'approved'}}:home;break;case 'oasis_mfa_recovery_context':value={};break;case 'oasis_leadership_resources':value={eligible:true};break;case 'my_role':value='owner';break;case 'oasis_member_activity':value={summary:{attended:4}};break;case 'oasis_graphics':value={has_photo:false};break;case 'oasis_attendance':value={card:{name:'Fixture Member',code:'OWBC-TEST'}};break;case 'oasis_family_dashboard':value={children:[]};break;case 'oasis_personal_journal':value=[];break;case 'oasis_devotional':value={items:[]};break;case 'oasis_devotional_catalog':value={current:{id:'fixture-dev',title:'Fresh Strength for a New Season',scripture_ref:'Deuteronomy 11:12',publish_day:'2027-01-02'}};break;case 'oasis_library_catalog':value=[];break;}return {data:value,error:null}},from(){const q={select(){return q},eq(){return q},order(){return q},range(){return Promise.resolve({data:[],error:null})},maybeSingle(){return Promise.resolve({data:{},error:null})},then(cb){return Promise.resolve({data:[],error:null}).then(cb)}};return q}}}};"""
try:
 time.sleep(.4)
 with sync_playwright() as playwright:
  browser=playwright.chromium.launch(executable_path='/usr/bin/chromium',args=['--no-sandbox','--disable-dev-shm-usage'])
  context=browser.new_context(viewport={'width':390,'height':844},service_workers='block')
  context.route('**/app/supabase.js',lambda route:route.fulfill(status=200,content_type='text/javascript',body=fixture))
  page=context.new_page()
  errors=[]
  page.on('pageerror',lambda error:errors.append(str(error)))
  page.goto('http://127.0.0.1:8769/app/?view=profile')
  page.get_by_text('Fixture Member',exact=True).wait_for()
  page.get_by_text('Leadership workspace',exact=True).wait_for()
  assert page.get_by_text('Fixture Member',exact=True).bounding_box()['y']<page.get_by_text('Leadership workspace',exact=True).bounding_box()['y']
  assert page.get_by_text('My membership profile',exact=True).bounding_box()['y']<page.get_by_text('Staff tools',exact=True).first.bounding_box()['y']
  page.screenshot(path='/tmp/oasis-pwa-account.png',full_page=True)
  page.get_by_role('button',name='View membership card').click();page.get_by_text('OWBC-TEST',exact=True).wait_for();assert page.locator('canvas.member-id-qr').count()==1
  assert '/app/' in page.url
  page.goto('http://127.0.0.1:8769/app/?view=member-details');page.get_by_text('08000000000',exact=True).wait_for()
  page.goto('http://127.0.0.1:8769/app/?view=member-departments');page.get_by_text('Media',exact=True).first.wait_for()
  page.goto('http://127.0.0.1:8769/app/?view=grow');page.get_by_text('Verse of the day · KJV',exact=True).wait_for()
  page.screenshot(path='/tmp/oasis-pwa-grow.png',full_page=True)
  assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
  assert not errors,errors
  print('PWA account ordering, card QR, in-app profiles and departments, Grow verse, mobile layout: PASS')
  browser.close()
finally:server.terminate()
