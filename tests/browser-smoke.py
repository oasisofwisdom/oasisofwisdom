from playwright.sync_api import sync_playwright
from pathlib import Path
import json
with sync_playwright() as p:
 b=p.chromium.launch(headless=True)
 pg=b.new_page(viewport={'width':1440,'height':1000})
 errors=[]
 pg.on('pageerror',lambda e: errors.append(str(e)))
 base='http://127.0.0.1:8000/'
 reports=[]
 for f in ['index.html','about.html','ministries.html','calendar.html','media.html','watch-live.html','gallery.html','news.html','prophecy.html','resources.html','connect.html','first-timer.html','member-update.html','form.html?f=youth-update','giving.html','bbc.html','privacy.html','search.html','admin/']:
  pg.goto(base+f,wait_until='domcontentloaded');pg.wait_for_timeout(150)
  reports.append((f,pg.locator('h1').first.inner_text(),pg.evaluate('document.documentElement.scrollWidth <= innerWidth')))
 pg.goto(base+'index.html');pg.wait_for_timeout(250);pg.screenshot(path='/tmp/oasis-home.png',full_page=True)
 pg.goto(base+'calendar.html');pg.locator('#evmonth').select_option('3');assert 'Good Friday' in pg.locator('#event-results').inner_text();assert 'Christmas Service' not in pg.locator('#event-results').inner_text();pg.locator('#event-results button').first.click();assert pg.locator('dialog').is_visible();pg.locator('dialog button').first.click();pg.locator('#next-month').click();assert 'February' in pg.locator('#month-title').inner_text()
 pg.goto(base+'first-timer.html');pg.wait_for_selector('#response-form'); assert pg.locator('button[type=submit]').is_disabled();assert pg.locator('canvas').count()==1
 print('Visitor QR title:',pg.locator('canvas').get_attribute('aria-label'))
 pg.goto(base+'admin/');pg.locator('#demo').click();pg.screenshot(path='/tmp/oasis-admin.png',full_page=True);pg.locator('[data-tab=forms]').click();pg.locator('[data-form=youth-update]').click();pg.locator('#add-field').click();pg.locator('[data-f-key]').last.fill('preferred_contact');pg.locator('[data-f-label]').last.fill('Preferred contact method');pg.locator('#form-editor button[type=submit]').click();assert 'Preview form edited' in pg.locator('#admin-status').inner_text()
 pg.locator('[data-tab=content]').click();pg.locator('#admin-kind').select_option('monthly');assert 'Month of Divine Insight' in pg.locator('#content-list').inner_text()
 pg.locator('[data-tab=members]').click();assert 'Graduated' in pg.locator('#workspace').inner_text()
 pg.goto(base+'bbc.html')
 for i,j in enumerate([0,1,0,1,2]):pg.locator(f'[name=q{i}][value="{j}"]').check()
 pg.locator('#practice button').click();assert '5 of 5' in pg.locator('#practice-score').inner_text()
 pg.set_viewport_size({'width':390,'height':844})
 pg.goto(base+'index.html');pg.wait_for_timeout(450);pg.screenshot(path='/tmp/oasis-mobile.png',full_page=True);assert pg.evaluate('document.documentElement.scrollWidth <= innerWidth');pg.locator('#menu').click();assert pg.locator('#navigation').is_visible()
 pg.goto(base+'member-update.html');pg.wait_for_selector('#response-form');pg.screenshot(path='/tmp/oasis-member.png',full_page=True);assert pg.evaluate('document.documentElement.scrollWidth <= innerWidth')
 print('Pages:',reports);print('Errors:',errors);assert not errors
 b.close()
