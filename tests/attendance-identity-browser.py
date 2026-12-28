"""Local, fictional-data UI rehearsal: does not contact the church or Supabase."""
from pathlib import Path
from urllib.parse import urlparse
from playwright.sync_api import sync_playwright, expect
import shutil

ROOT = Path(__file__).resolve().parents[1]
MOCK_API = """
window.calls=[];
window.OasisAPI={rpc:async(_name,{action,payload})=>{
 calls.push({action,payload});
 if(action==='sessions')return [{id:'session-a',title:'First meeting',starts_at:'2027-01-01T07:00:00Z'},{id:'session-b',title:'Second meeting',starts_at:'2027-01-01T09:00:00Z'}];
 if(action==='visitor_checkin')return {ok:true,already:true,visitor_code:'OWBC-V-123'};
 if(action==='checkin')return {ok:true,linked_member:true};
 if(payload.identity_response==='yes')return {ok:true,visitor_code:'OWBC-V-123'};
 if(payload.identity_response==='review')return {ok:true,review_pending:true};
 return {ok:false,identity_confirmation:'match',match_key:'mock-confirmation',registered_name:'Fictional Registered Guest',phone_hint:'070••••001',email_hint:'g•••@e•••.invalid',email_registered:true};
}};
"""

def route_file(route):
    path = urlparse(route.request.url).path
    if path == '/assets/config.js':
        return route.fulfill(content_type='application/javascript', body='')
    if path == '/assets/api.js':
        return route.fulfill(content_type='application/javascript', body=MOCK_API)
    f = ROOT / path.lstrip('/')
    if f.is_dir():
        f = f / 'index.html'
    if f.is_file():
        return route.fulfill(path=str(f))
    return route.fulfill(status=404, body='Not found')

def open_guest(page, kind='Visitor'):
    page.get_by_role('button',name="I don't have or can't remember my number").click()
    page.locator(f'input[name=kind][value="{kind}"]').check(force=True)
    page.locator('#guest-name').fill('Fictional Guest')
    page.locator('#guest-phone').fill('07000000001')
    page.locator('#guest-email').fill('guest@example.invalid')
    page.locator('#guest-consent').check()
    page.locator('#attendance-submit').click()
    expect(page.locator('#identity-title')).to_have_text('Is this you?')
    expect(page.locator('#identity-name')).to_have_text('Fictional Registered Guest')
    expect(page.locator('#identity-contact')).to_have_text('Registered phone: 070••••001')
    expect(page.locator('#identity-email')).to_have_text('Registered email: g•••@e•••.invalid')
    assert page.evaluate("calls.at(-1).payload.identity_response===undefined")

with sync_playwright() as p:
    chromium = shutil.which('chromium')
    browser=p.chromium.launch(executable_path=chromium, headless=True, args=['--no-sandbox']) if chromium else p.chromium.launch()
    page=browser.new_page(viewport={'width':375,'height':760},is_mobile=True,has_touch=True)
    errors=[]
    page.on('pageerror', lambda error: errors.append(error))
    page.route('http://oasis.test/**',route_file)
    page.goto('http://oasis.test/attendance/?service=session-b')
    expect(page.locator('#service')).to_have_value('session-b')
    open_guest(page)
    page.locator('#identity-yes').click()
    expect(page.locator('#confirmation-title')).to_have_text('Attendance recorded')
    expect(page.locator('#visitor-reference-code')).to_have_text('OWBC-V-123')
    expect(page.locator('#complete-profile')).to_be_hidden()
    page.locator('#another-checkin').click()
    open_guest(page)
    page.locator('#identity-no').click()
    expect(page.locator('#identity-review')).to_be_visible()
    page.locator('#identity-review').click()
    expect(page.locator('#confirmation-message')).to_contain_text('church team will review')
    expect(page.locator('#visitor-reference')).to_be_hidden()
    page.locator('#another-checkin').click()
    open_guest(page,'First-timer')
    page.locator('#identity-yes').click()
    expect(page.locator('#complete-profile')).to_have_attribute('href','/first-timer/')
    page.locator('#another-checkin').click()
    page.get_by_role('button',name='I have an OWBC-V visitor number').click()
    page.locator('#visitor-number').fill('123')
    page.locator('#visitor-phone').fill('07000000001')
    page.locator('#attendance-submit').click()
    expect(page.locator('#confirmation-title')).to_have_text('Already checked in')
    expect(page.locator('#visitor-reference-code')).to_have_text('OWBC-V-123')
    assert page.evaluate("document.documentElement.scrollWidth<=innerWidth")
    assert not errors, errors
    browser.close()
    print('Passed mobile attendance: service-specific QR, yes/no/review, first-timer form, returning visitor number, no horizontal overflow.')
