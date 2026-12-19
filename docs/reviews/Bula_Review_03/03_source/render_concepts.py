from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
out=Path(__file__).resolve().parent.parent/'02_proposed_UI'
BASE='/usr/share/fonts/truetype/dejavu/'
C={'bg':'#F8F3EB','card':'#FFFFFF','ink':'#30251E','muted':'#74665A','brown':'#543427','gold':'#E3A941','border':'#E5DACE','green':'#28785D','red':'#B94C35','blue':'#356B9E','pale':'#E8F2ED','warn':'#FBECCF','dark':'#211B18','darkcard':'#352A24'}
def font(s,b=False):return ImageFont.truetype(BASE+('DejaVuSans-Bold.ttf' if b else 'DejaVuSans.ttf'),s)
def canvas(w,h,bg='bg'):
 global im,d,W,H
 W,H=w,h;im=Image.new('RGB',(w,h),C[bg]);d=ImageDraw.Draw(im)
def text(x,y,s,size=18,b=False,color='ink'):
 d.text((x,y),str(s),font=font(size,b),fill=C.get(color,color),anchor='lt')
def right(x,y,s,size=18,b=False,color='ink'):
 d.text((x,y),str(s),font=font(size,b),fill=C.get(color,color),anchor='rt')
def box(x,y,w,h,fill='card',r=14,outline='border'):
 d.rounded_rectangle((x,y,x+w,y+h),r,fill=C.get(fill,fill),outline=C.get(outline,outline) if outline else None,width=1)
def line(x,y,w,color='border'): d.line((x,y,x+w,y),fill=C.get(color,color),width=1)
def tag(x,y,s,kind='green'):
 bg={'green':'pale','red':'#F7E1DC','gold':'warn','muted':'#EDE6DD','blue':'#E7EFF8'}[kind]
 w=int(d.textlength(s,font=font(13,True)))+22;box(x,y,w,27,bg,7,None);text(x+11,y+7,s,13,True,kind);return w
def button(x,y,w,s,fill='brown'):
 box(x,y,w,44,fill,9,None);d.text((x+w/2,y+22),s,font=font(15,True),fill='white',anchor='mm')
def sidebar(active):
 box(0,0,224,H,'brown',0,None);text(22,25,'Bula',28,True,'gold');text(22,67,'SELAM CAFÉ',13,True,'#D6BCA7')
 names=['Overview','Menu & categories','Tables & QR','Orders & bills','Kitchen','Payments','Tips','Supplies & expenses','Reports','Employees','Roles & permissions','Devices & hub','Audit history','Backup & recovery','Settings','Subscription']
 for i,n in enumerate(names):
  y=110+i*37
  if n==active:box(12,y-5,200,34,'#77513F',7,None)
  text(25,y,n,15,n==active,'#FFFFFF' if n==active else '#E2D1C4')
 text(22,H-38,'Owner · Selamawit H.',14,False,'#E2D1C4')
def heading(t,sub,x=254,dark=False):
 text(x,28,t,29,True,'#FFFFFF' if dark else 'ink');text(x,67,sub,15,False,'#C6B7AA' if dark else 'muted')
def footer(name,dark=False):
 text(254 if W>900 else 22,H-24,'Bula · UI concept · Synthetic data',12,False,'#C6B7AA' if dark else 'muted');im.save(out/(name+'.png'))
def metric(x,y,w,label,value,desc):
 box(x,y,w,108);text(x+16,y+14,label,15,False,'muted');text(x+16,y+39,value,25,True);text(x+16,y+78,desc,13,False,'muted')
def listrow(x,y,w,a,b,sub=None,dark=False):
 text(x,y,a,17,True,'#FFFFFF' if dark else 'ink');right(x+w,y,b,15,True,'#D4C1AD' if dark else 'ink')
 if sub:text(x,y+24,sub,13,False,'#C6B7AA' if dark else 'muted')
 line(x,y+(48 if sub else 32),w,'#55453A' if dark else 'border')
def mobile_head(t,sub):
 text(20,18,'Bula',18,True,'brown');text(20,53,t,27,True);text(20,88,sub,14,False,'muted')
def mobile_footer(name):text(20,H-23,'Bula · Design concept · Demo data',12,False,'muted');im.save(out/(name+'.png'))
# owner
canvas(1440,840);sidebar('Overview');heading('Restaurant overview','Selam Café & Restaurant · 19 Dec 2026')
button(1115,30,135,'Today');button(1265,30,145,'Export report')
tag(254,100,'Hub online');tag(365,100,'Cloud sync pending','gold');tag(545,100,'Off-device backup: yesterday','gold')
for i,(l,v,s) in enumerate([('Sales billed','46,870 ETB','+12% vs yesterday'),('Received payments','41,450 ETB','Cash 7,870 · Digital 33,580'),('Unpaid bills','5,420 ETB','6 open balances'),('Expenses','19,200 ETB','Recorded cash outflows'),('Tips due','655 ETB','Merchant-held'),('Orders','92','86 completed · 6 active')]):
 metric(254+(i%3)*390,143+(i//3)*123,374,l,v,s)
box(254,393,690,248);text(274,411,'Sales by hour',20,True);text(274,438,'ETB · today',13,False,'muted')
for j,v in enumerate([8000,6000,4000,2000,0]):
 yy=466+j*36;text(274,yy-5,f'{v:,}',11,False,'muted');line(322,yy,600)
for i,v in enumerate([.28,.42,.38,.64,1,.75,.46,.39,.34,.60,.78,.65]):
 x=330+i*49;box(x,610-int(v*144),31,int(v*144),'red' if i==4 else '#A87A55',5,None);text(x,617,str(i+8),11,False,'muted')
box(958,393,466,248);text(978,411,'Received by method',20,True)
for i,(a,b) in enumerate([('Cash','7,870 ETB · 19.0%'),('telebirr','20,000 ETB · 48.3%'),('CBE transfer','11,200 ETB · 27.0%'),('Other','2,380 ETB · 5.7%')]):listrow(978,451+i*43,426,a,b)
box(254,653,570,145);text(274,669,'Needs attention',19,True);listrow(274,704,530,'Unmatched receipt','2,145 ETB');listrow(274,746,530,'Low stock: Injera','46 pcs')
box(838,653,586,145);text(858,669,'Shift summary',19,True);listrow(858,704,546,'Cashier Meron','On shift');listrow(858,746,546,'Kitchen','4 tickets');footer('01_owner_overview')
# roles
canvas(1440,840);sidebar('Roles & permissions');heading('Roles & permissions','Configure access to this restaurant');button(1240,30,184,'Save changes')
box(254,112,330,680);text(274,132,'Role presets',20,True)
for i,(a,b) in enumerate([('Owner','Full control'),('Manager','Delegated operations'),('Waiter','3 staff assigned'),('Cashier','1 staff assigned'),('Kitchen','1 staff assigned'),('Storekeeper','Not assigned'),('Accountant','Financial reports')]):
 y=175+i*83;box(274,y,290,70,'#F9EFDF' if i==2 else 'bg',9,'#A87A55' if i==2 else 'border');text(286,y+12,a,17,True);text(286,y+38,b,13,False,'muted')
box(600,112,824,680);text(620,132,'Waiter permissions',21,True);text(620,163,'Default deny · assigned tables only',14,False,'muted')
box(620,195,784,40,'bg',5,None);text(632,207,'ACTION',13,True,'muted');text(1120,207,'ACCESS',13,True,'muted');text(1260,207,'SCOPE',13,True,'muted')
for i,(a,b,c) in enumerate([('View assigned orders','Allow','Assigned'),('View other table occupancy','Allow','No amounts'),('Create and add items','Allow','Assigned'),('Mark food served','Allow','Assigned'),('View own tips','Allow','Own'),('Confirm payment / payout','Deny','—'),('View financial reports','Deny','—'),('Export or restore data','Deny','—')]):
 y=250+i*55;text(632,y+4,a,17);tag(1120,y,b,'green' if b=='Allow' else 'muted');text(1260,y+4,c,15,False,'muted');line(620,y+40,784)
box(620,705,784,65,'warn',9,None);text(635,718,'Owner reauthentication required for changes.',16,True);text(635,744,'Authorization enforced by hub and cloud, not just menus.',14);footer('02_roles_permissions')
# backup
canvas(1440,840);sidebar('Backup & recovery');heading('Backup & recovery','Owner-only · Protect restaurant history');button(1070,30,145,'Backup now','green');button(1228,30,196,'Export encrypted')
metric(254,112,568,'Local snapshot','18:00 today','Verified · hourly snapshot');metric(838,112,586,'Off-device backup','Yesterday 18:00','Last verified · internet pending')
box(254,236,1170,53,'warn',8,None);text(270,251,'Local-only backups do not protect against a lost or destroyed tablet.',17,True,'brown')
box(254,304,568,260);text(274,323,'Backup schedule',20,True)
for i,(a,b) in enumerate([('Automatic local backup','On'),('Frequency','Every hour'),('Cloud backup','On'),('Version retention','30 days'),('Recovery key','Manage')]):listrow(274,362+i*37,528,a,b)
box(838,304,586,260);text(858,323,'Recovery',20,True);text(858,360,'Restore to a new authorized hub.',17);text(858,386,'Validate the backup before activation.',16,False,'muted');listrow(858,423,546,'Last recovery drill','Not tested');listrow(858,460,546,'Old hub','Fence and revoke');button(858,507,200,'Restore backup')
box(254,580,1170,200);text(274,598,'Backup history',20,True)
for i,(a,b) in enumerate([('19 Dec · 18:00   Local   r12049','Verified'),('18 Dec · 18:00   Encrypted cloud   r11817','Verified'),('18 Dec · 17:00   Local   r11801','Verified')]):listrow(274,635+i*41,1130,a,b)
footer('03_backup_recovery')
# login
canvas(430,910);mobile_head('Who is working?','Selam Café · Shared lobby tablet')
tag(20,118,'Hub online')
for i,(a,n,r) in enumerate([('AK','Abebe','Waiter'),('HA','Hirut','Waiter'),('MG','Meron','Cashier'),('TB','Tigist','Kitchen')]):
 x=20+(i%2)*202;y=162+(i//2)*92;box(x,y,188,80,'#F9EFDF' if i==0 else 'card');box(x+12,y+16,46,46,'brown',23,None);text(x+21,y+30,a,15,True,'#FFFFFF');text(x+70,y+18,n,17,True);text(x+70,y+43,r,13,False,'muted')
box(20,356,390,490);text(112,374,'Abebe Kebede',20,True);text(89,405,'Enter your personal PIN',16,False,'muted')
for i in range(4):box(145+i*38,445,18,18,'#E4D9CB',9,None)
for i,v in enumerate(['1','2','3','4','5','6','7','8','9','Clear','0','⌫']):
 x=43+(i%3)*119;y=484+(i//3)*66;box(x,y,106,56,'bg',9);d.text((x+53,y+28),v,font=font(20,True),fill=C['ink'],anchor='mm')
button(43,758,344,'Sign in');text(40,812,'Need help? Contact your owner.',13,False,'muted');mobile_footer('04_staff_login')
# waiter
canvas(430,950);mobile_head('Order · T2','Abebe · Waiter');tag(20,118,'Hub online');tag(133,118,'Cloud paused','gold')
box(20,159,390,75);text(34,173,'Table T2 · Visit #204',18,True);text(34,202,'3 guests · Assigned to you',14,False,'muted')
box(20,246,390,44);text(35,260,'Search dishes',16,False,'muted')
for i,(a,x) in enumerate([('All',20),('Breakfast',82),('Drinks',210)]):tag(x,306,a,'muted')
box(20,346,390,342);text(34,363,'Quick order',19,True)
for i,(a,v) in enumerate([('Firfir','300 ETB'),('Ful','260 ETB'),('Chechebsa','320 ETB'),('Doro Wat','950 ETB'),('Shiro','280 ETB'),('Macchiato','100 ETB')]):
 y=400+i*45;text(35,y,a,16,True);right(353,y,v,14,False,'muted');box(364,y-5,31,31,'brown',6,None);text(373,y+1,'+',19,True,'#FFFFFF')
box(20,700,390,147);text(34,715,'Draft additions',19,True);listrow(34,749,362,'Firfir × 1','300 ETB');listrow(34,786,362,'Ful × 1','260 ETB');text(34,825,'Previously sent items are not resent.',12,False,'muted')
button(20,860,390,'Review & send · 560 ETB','red');mobile_footer('05_waiter_quick_pos')
# kitchen
canvas(1440,810,'dark');heading('Kitchen display','3 pending preparation · 1 ready for waiter',25,True);tag(1160,34,'Hub online');button(1280,25,130,'History')
def kitchen_ticket(x,y,w,h,t,no,who,items,status,action):
 box(x,y,w,h,'darkcard',12,'#55453A');box(x,y,w,5,status,2,None);text(x+18,y+20,t,26,True,'#FFFFFF');text(x+90,y+27,no,15,False,'#D4C1AD');text(x+18,y+58,who,15,False,'#D4C1AD')
 for i,(a,b) in enumerate(items):listrow(x+18,y+100+i*43,w-36,a,b,dark=True)
 button(x+18,y+h-62,w-36,action,status)
for x,t,col in [(24,'New (2)','blue'),(500,'Preparing (1)','gold'),(976,'Ready (1)','green')]:text(x,116,t,22,True,'#FFFFFF')
kitchen_ticket(24,151,452,295,'T5','#143','Abebe · 10 min waiting',[('2 × Shekla Tibs','New'),('1 × Shiro','Fasting'),('3 × Water','New')],'blue','Start preparation')
kitchen_ticket(24,461,452,246,'T11','#146','Dawit · Guest QR',[('1 × Shiro','Fasting'),('2 × Tea','New')],'blue','Start preparation')
kitchen_ticket(500,151,452,295,'T4','#142','Hirut · Started 11 min ago',[('2 × Beyaynetu','1 of 2 ready'),('2 × Buna','0 of 2 ready')],'gold','Update quantities')
box(500,461,452,154,'darkcard',12,'#55453A');text(518,480,'Problem with an item?',19,True,'#FFFFFF');text(518,513,'Record quantity, return or reject reason.',15,False,'#C6B7AA');button(518,553,416,'Report issue','red')
kitchen_ticket(976,151,440,280,'T9','#144','Dawit · Ready 2 min ago',[('2 × Ful','Ready'),('2 × Macchiato','Ready')],'green','Notify waiter')
box(976,447,440,96,'darkcard',12,'#55453A');text(994,464,'Waiter confirms delivery.',17,True,'#FFFFFF');text(994,493,'Kitchen cannot close customer bills.',15,False,'#C6B7AA');footer('06_kitchen_display',True)
# cashier
canvas(1440,800);heading('Cashier & reconciliation','Meron · Current shift',26);tag(1158,35,'Hub online');button(1270,26,145,'Shift summary')
box(25,112,440,326);text(45,133,'Open bills',21,True)
for i,(a,b) in enumerate([('T5 · Abebe','700 ETB'),('T2','2,761 ETB'),('T4','1,122 ETB'),('T11','396 ETB')]):listrow(45,178+i*55,400,a,b)
box(25,455,440,268);text(45,476,'Unmatched receipts',21,True);listrow(45,523,400,'telebirr · 730 ETB','Review');listrow(45,571,400,'CBE · 1,200 ETB','Review');text(45,641,'Select a receipt to review its reference.',14,False,'muted')
box(483,112,932,174);text(503,133,'Bill · T5 / Visit #204',21,True)
for i,(a,b) in enumerate([('Bill total','700 ETB'),('Paid','0 ETB'),('Outstanding','700 ETB')]):listrow(503,173+i*34,892,a,b)
box(483,302,932,421);text(503,322,'Review digital payment',21,True)
for i,(a,b) in enumerate([('Provider','telebirr'),('Receipt reference','•••• 4931'),('Received','730 ETB'),('Apply to bill','700 ETB'),('Customer-confirmed tip','30 ETB'),('Tip beneficiary','Abebe Kebede')]):listrow(503,365+i*38,892,a,b)
box(503,600,892,36,'warn',7,None);text(517,610,'Confirm reference and context; amount alone is not proof.',15,True,'brown');button(503,653,206,'Confirm allocation','green');button(724,653,198,'Leave unmatched');footer('07_cashier_payment')
# customer
canvas(430,950);mobile_head('Selam Café','Bole · Addis Ababa');box(20,120,390,116);text(34,137,'Table T7 · Active visit',18,True);tag(34,166,'Verified');button(150,168,112,'Call waiter');button(270,168,124,'Request bill')
box(20,250,390,44);text(35,264,'Search menu',16,False,'muted')
for x,a in [(20,'All'),(80,'Breakfast'),(210,'Drinks')]:tag(x,310,a,'muted')
box(20,350,390,330);text(34,366,'Menu',20,True)
for i,(a,v) in enumerate([('Firfir','300 ETB'),('Ful','260 ETB'),('Chechebsa','320 ETB'),('Doro Wat','950 ETB'),('Shiro','280 ETB'),('Macchiato','100 ETB')]):
 y=402+i*43;text(35,y,a,16,True);right(352,y,v,14,False,'muted');box(364,y-5,31,31,'brown',6,None);text(373,y+1,'+',19,True,'#FFFFFF')
box(20,696,390,100);text(34,712,'Your cart · 2 items',18,True);text(34,745,'560 ETB · Review before sending',15,False,'muted')
button(20,813,390,'Review order','red');text(20,874,'Offline? Ask your waiter to place the order.',13,False,'muted');mobile_footer('08_guest_qr_menu')
# devices
canvas(1440,840);sidebar('Devices & hub');heading('Devices & hub','Owner-only · Selam Café');button(1260,30,164,'Pair device')
box(254,112,1170,218);text(274,130,'Lobby tablet · Authoritative hub',22,True);text(274,167,'Generation 4 · Health check passed',15,False,'muted');tag(1220,135,'Online')
for i,(a,b,c) in enumerate([('Local Wi-Fi','Connected','Kitchen reachable'),('Cloud sync','Paused','WAN unavailable'),('Pending events','12','Awaiting sync')]):metric(274+i*382,203,366,a,b,c)
box(254,346,1170,250);text(274,365,'Paired devices',22,True)
for i,(a,b) in enumerate([('Lobby tablet · Hub + staff','Online · Primary'),('Kitchen tablet · Kitchen client','Online · Manage'),('Payment phone · Receipt ingestion','Offline · Manage')]):listrow(274,410+i*51,1130,a,b)
box(254,612,1170,160);text(274,632,'Replace failed hub',22,True);text(274,668,'Restore verified backup, revoke the old generation, and pair clients again.',17);text(274,695,'Only one authoritative hub may write.',15,False,'muted');button(1130,696,274,'Start owner recovery');footer('09_devices_hub')
# tips
canvas(1440,840);sidebar('Tips');heading('Waiter tips & payouts','Today · Owner / authorized manager');button(1232,30,192,'Payout history')
for i,(a,b,c) in enumerate([('Total tips earned','1,050 ETB','Cash + digital'),('Already held by waiters','395 ETB','Direct cash; no payout'),('Merchant-held payable','655 ETB','Verified digital tips')]):metric(254+i*390,112,374,a,b,c)
box(254,236,1170,283);text(274,257,'Waiter settlement',21,True)
headers=[(274,'WAITER'),(555,'EARNED'),(740,'CASH HELD'),(920,'PAID OUT'),(1110,'DUE')]
for x,t in headers:text(x,308,t,13,True,'muted')
for i,(n,e,c,p,due) in enumerate([('Abebe Kebede','445 ETB','180 ETB','0 ETB','265 ETB'),('Hirut Alemu','405 ETB','95 ETB','0 ETB','310 ETB'),('Dawit Tesfaye','200 ETB','120 ETB','0 ETB','80 ETB')]):
 y=346+i*55
 for x,v in zip([274,555,740,920,1110],[n,e,c,p,due]):text(x,y,v,17,x in [274,1110],'green' if x==1110 else 'ink')
 line(274,y+36,1130)
box(254,535,1170,246);text(274,554,'Review payout · Abebe Kebede',20,True);listrow(274,594,1130,'Merchant-held balance due','265 ETB');listrow(274,632,1130,'Method / reference','Record actual payout');text(274,686,'Payout requires authorization and a unique audit reference.',16,False,'muted');button(1178,714,226,'Authorize payout','green');footer('10_tips_settlement')
# supplies
canvas(1440,840);sidebar('Supplies & expenses');heading('Supplies & expenses','Today · Inventory and purchasing');button(1030,30,175,'Receive supplies','green');button(1220,30,204,'Record expense')
tag(254,108,'Stock counts');tag(380,108,'Purchases','muted');tag(487,108,'Expenses','muted')
box(254,151,1170,340);text(274,173,'Physical stock',21,True);text(274,205,'Last counted today at 08:00 · manual counts and adjustments',15,False,'muted')
for x,t in [(274,'ITEM'),(650,'LAST COUNT'),(840,'LOW THRESHOLD'),(1060,'STATUS')]:text(x,243,t,13,True,'muted')
for i,(a,b,c,s) in enumerate([('Injera','46 pcs','60 pcs','Low'),('Teff flour','38 kg','10 kg','OK'),('Berbere','2.5 kg','3 kg','Low'),('Cooking oil','5 L','3 L','OK')]):
 y=278+i*48
 for x,v in [(274,a),(650,b),(840,c)]:text(x,y,v,17,x==274)
 tag(1060,y-3,s,'red' if s=='Low' else 'green');line(274,y+34,1130)
box(254,507,570,274);text(274,527,'Recent supply receipts',20,True);listrow(274,568,530,'Potatoes · 10 kg','Received');listrow(274,613,530,'Cooking oil · 5 L','Received');text(274,675,'Receiving a purchase is not a second expense.',14,False,'muted')
box(838,507,586,274);text(858,527,'Expense review',20,True);listrow(858,568,546,'Supplier payment','1,500 ETB');listrow(858,613,546,'Utilities','700 ETB');text(858,675,'Link supplier payments to purchase references.',14,False,'muted');footer('11_supplies_expenses')
