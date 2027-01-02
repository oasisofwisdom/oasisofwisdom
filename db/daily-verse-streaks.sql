-- Only account-scoped day markers and distinct public media IDs; no private note contents.
alter table oasis_private.engagement_events drop constraint engagement_events_kind_check;
alter table oasis_private.engagement_events add constraint engagement_events_kind_check check(kind in ('audio','video','bible','login','verse'));
alter table oasis_private.engagement_preferences alter column wrapped_enabled set default true;
create or replace function oasis_private.engagement_dispatch(a text,p jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid(); d date:=(clock_timestamp() at time zone 'Africa/Lagos')::date;
 y integer:=extract(year from d)::integer; target_year integer;
 start_day date; end_day date; last_day date; cursor_day date; streak integer:=0; max_streak integer:=0;
 restored_count integer; streaks jsonb; checked boolean; enabled boolean; member_key uuid; k text; item_key text;
begin
 if u is null or not oasis_private.mfa_ok() or not exists(select 1 from auth.users au join oasis_private.portal_accounts pa on pa.user_id=au.id where au.id=u and au.email_confirmed_at is not null and not coalesce(au.is_anonymous,false) and pa.state<>'declined') then raise exception 'Verified My Oasis account required' using errcode='42501'; end if;
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>2000 then raise exception 'Invalid request';end if;
 perform pg_advisory_xact_lock(hashtextextended(u::text,20270102));
 select coalesce((select wrapped_enabled from oasis_private.engagement_preferences where user_id=u),true) into enabled;
 if a='preference' then
  enabled:=coalesce((p->>'enabled')::boolean,false);
  insert into oasis_private.engagement_preferences(user_id,wrapped_enabled) values(u,enabled) on conflict(user_id) do update set wrapped_enabled=excluded.wrapped_enabled;
  if not enabled then
   insert into oasis_private.engagement_events(user_id,day,kind,item) select distinct u,day,kind,'daily' from oasis_private.engagement_events where user_id=u and kind in ('audio','video','bible') on conflict do nothing;
   delete from oasis_private.engagement_events where user_id=u and kind in ('audio','video','bible') and item<>'daily';end if;
 elsif a='record' then
  k:=p->>'kind';item_key:=p->>'item';
  if k is null or k not in ('audio','video','bible','login','verse') or item_key is null or length(item_key) not between 1 and 180 then raise exception 'Invalid engagement event';end if;
  if k='login' then item_key:='daily';end if;
  if k='verse' then
   if item_key<>d::text then raise exception 'Only today’s verse qualifies';end if;
   insert into oasis_private.engagement_days(user_id,day)
   select u,d where exists(select 1 from oasis_private.engagement_events where user_id=u and day=d and kind='login') on conflict do nothing;
  end if;
  if not enabled and k in ('audio','video','bible') then item_key:='daily';end if;
  if k in ('login','verse') or (select count(*) from oasis_private.engagement_events where user_id=u and day=d)<250 then insert into oasis_private.engagement_events(user_id,day,kind,item) values(u,d,k,item_key) on conflict do nothing;end if;
  if k='login' and exists(select 1 from oasis_private.engagement_events where user_id=u and day=d and kind='verse') then
   insert into oasis_private.engagement_days(user_id,day) values(u,d) on conflict do nothing;
  end if;
  return jsonb_build_object('ok',true,'enabled',enabled);
 elsif a='checkin' then
  insert into oasis_private.engagement_events(user_id,day,kind,item) values(u,d,'login','daily') on conflict do nothing;
  if exists(select 1 from oasis_private.engagement_events where user_id=u and day=d and kind='verse') then insert into oasis_private.engagement_days(user_id,day) values(u,d) on conflict do nothing;end if;
 elsif a='restore' then
  -- One missed calendar day; the next day's check-in has to be present. 3 restorations per missed day's year.
  if not exists(select 1 from oasis_private.engagement_days where user_id=u and day=d and not restored)
    or not exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-2)
    or exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-1)
    or (select count(*) from oasis_private.engagement_days where user_id=u and restored and extract(year from day)=extract(year from d-1))>=3
  then raise exception 'No eligible missed day to restore';end if;
  insert into oasis_private.engagement_days(user_id,day,restored) values(u,d-1,true);
 elsif a='wrapped' then
  target_year:=coalesce((p->>'year')::integer,y);
  if target_year<2027 or target_year>y then raise exception 'Choose an available year';end if;
  if not enabled then return jsonb_build_object('enabled',false);end if;
  start_day:=make_date(target_year,1,1);end_day:=make_date(target_year+1,1,1);
  select member_id into member_key from oasis_private.portal_accounts where user_id=u and state='approved';
  select coalesce(max(n),0) into max_streak from (select count(*)::integer n from (select day, day-(row_number() over(order by day))::integer as grp from oasis_private.engagement_days where user_id=u and day>=start_day and day<end_day) q group by grp) x;
  return jsonb_build_object('enabled',true,'year',target_year,'checkins',(select count(*) from oasis_private.engagement_days where user_id=u and day>=start_day and day<end_day and not restored),'longest_streak',max_streak,
   'restorations',(select count(*) from oasis_private.engagement_days where user_id=u and day>=start_day and day<end_day and restored),
   'daily_verses',(select count(distinct day) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='verse'), 'audio_sermons',(select count(distinct item) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='audio'),
   'video_sermons',(select count(distinct item) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='video'),
   'bible_chapters',(select count(distinct item) from oasis_private.engagement_events where user_id=u and day>=start_day and day<end_day and kind='bible'),
   'devotionals',(select count(*) from oasis_private.devotional_reading where user_id=u and (read_at at time zone 'Africa/Lagos')::date>=start_day and (read_at at time zone 'Africa/Lagos')::date<end_day),
   'notes',(select count(*) from oasis_private.personal_journal where user_id=u and kind='note' and (created_at at time zone 'Africa/Lagos')::date>=start_day and (created_at at time zone 'Africa/Lagos')::date<end_day),
   'reading_plan_days',(select count(*) from oasis_private.ops_reading where user_id=u and plan_year=target_year),
   'services',(select count(distinct t.programme_id) from oasis_private.ops_participants t join oasis_private.ops_programmes pr on pr.id=t.programme_id where (t.user_id=u or (member_key is not null and t.member_id=member_key)) and t.attended_at is not null and t.attendance_superseded_by is null and not pr.attendance_test and (t.attended_at at time zone 'Africa/Lagos')::date>=start_day and (t.attended_at at time zone 'Africa/Lagos')::date<end_day));
 elsif a<>'status' then raise exception 'Unknown engagement action';end if;
 select max(day) into last_day from oasis_private.engagement_days where user_id=u and day<=d;
 checked:=last_day is not distinct from d;
 if last_day>=d-1 then cursor_day:=last_day;while exists(select 1 from oasis_private.engagement_days where user_id=u and day=cursor_day) loop streak:=streak+1;cursor_day:=cursor_day-1;end loop;end if;
 select count(*)::integer into restored_count from oasis_private.engagement_days where user_id=u and restored and extract(year from day)=y;
 select jsonb_object_agg(category,jsonb_build_object('current',coalesce(current_streak,0),'today',coalesce(done,false))) into streaks
 from (select k.category,(select count(*) from (
  select day,day-(row_number() over(order by day))::int as grp from (select distinct day from oasis_private.engagement_events where user_id=u and kind=k.category and day<=d) z
 ) g where grp=(select day-(row_number() over(order by day))::int from (select distinct day from oasis_private.engagement_events where user_id=u and kind=k.category and day<=d) m order by day desc limit 1) and (select max(day) from oasis_private.engagement_events where user_id=u and kind=k.category and day<=d)>=d-1) as current_streak,
 exists(select 1 from oasis_private.engagement_events where user_id=u and day=d and kind=k.category) as done
 from (values('login'),('verse'),('bible'),('audio'),('video')) k(category)) s;
 return jsonb_build_object('categories',streaks,'day',d,'checked_in',checked,'streak',streak,'wrapped_enabled',enabled,'restorations_left',greatest(0,3-restored_count),'can_restore',checked and exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-2) and not exists(select 1 from oasis_private.engagement_days where user_id=u and day=d-1) and (select count(*) from oasis_private.engagement_days where user_id=u and restored and extract(year from day)=extract(year from d-1))<3);
end $$;

create table if not exists oasis_private.daily_verse_calendar (day_number integer primary key check(day_number between 1 and 365), reference text not null, verse_text text not null);
alter table oasis_private.daily_verse_calendar enable row level security;
revoke all on oasis_private.daily_verse_calendar from public,anon,authenticated;
insert into oasis_private.daily_verse_calendar(day_number,reference,verse_text) values
(1,'Matthew 1:1','The book of the generation of Jesus Christ, the son of David, the son of Abraham.'),
(2,'Matthew 2:12','And being warned of God in a dream that they should not return to Herod, they departed into their own country another way.'),
(3,'Genesis 7:1','And the LORD said unto Noah, Come thou and all thy house into the ark; for thee have I seen righteous before me in this generation.'),
(4,'Matthew 3:3','For this is he that was spoken of by the prophet Esaias, saying, The voice of one crying in the wilderness, Prepare ye the way of the Lord, make his paths straight.'),
(5,'Matthew 4:1','Then was Jesus led up of the Spirit into the wilderness to be tempted of the devil.'),
(6,'Genesis 14:18','And Melchizedek king of Salem brought forth bread and wine: and he [was] the priest of the most high God.'),
(7,'Matthew 5:3','Blessed [are] the poor in spirit: for theirs is the kingdom of heaven.'),
(8,'Matthew 6:24','¶ No man can serve two masters: for either he will hate the one, and love the other; or else he will hold to the one, and despise the other. Ye cannot serve God and mammon.'),
(9,'Matthew 7:21','¶ Not every one that saith unto me, Lord, Lord, shall enter into the kingdom of heaven; but he that doeth the will of my Father which is in heaven.'),
(10,'Genesis 24:1','And Abraham was old, [and] well stricken in age: and the LORD had blessed Abraham in all things.'),
(11,'Matthew 8:2','And, behold, there came a leper and worshipped him, saying, Lord, if thou wilt, thou canst make me clean.'),
(12,'Matthew 9:2','And, behold, they brought to him a man sick of the palsy, lying on a bed: and Jesus seeing their faith said unto the sick of the palsy; Son, be of good cheer; thy sins be forgiven thee.'),
(13,'Genesis 32:1','And Jacob went on his way, and the angels of God met him.'),
(14,'Matthew 10:13','And if the house be worthy, let your peace come upon it: but if it be not worthy, let your peace return to you.'),
(15,'Matthew 11:1','And it came to pass, when Jesus had made an end of commanding his twelve disciples, he departed thence to teach and to preach in their cities.'),
(16,'Matthew 12:1','At that time Jesus went on the sabbath day through the corn; and his disciples were an hungred, and began to pluck the ears of corn, and to eat.'),
(17,'Genesis 42:10','And they said unto him, Nay, my lord, but to buy food are thy servants come.'),
(18,'Matthew 13:1','The same day went Jesus out of the house, and sat by the sea side.'),
(19,'Matthew 14:12','And his disciples came, and took up the body, and buried it, and went and told Jesus.'),
(20,'Genesis 50:19','And Joseph said unto them, Fear not: for [am] I in the place of God?'),
(21,'Matthew 15:3','But he answered and said unto them, Why do ye also transgress the commandment of God by your tradition?'),
(22,'Matthew 16:6','¶ Then Jesus said unto them, Take heed and beware of the leaven of the Pharisees and of the Sadducees.'),
(23,'Matthew 17:4','Then answered Peter, and said unto Jesus, Lord, it is good for us to be here: if thou wilt, let us make here three tabernacles; one for thee, and one for Moses, and one for Elias.'),
(24,'Exodus 10:7','And Pharaoh’s servants said unto him, How long shall this man be a snare unto us? let the men go, that they may serve the LORD their God: knowest thou not yet that Egypt is destroyed?'),
(25,'Matthew 18:1','At the same time came the disciples unto Jesus, saying, Who is the greatest in the kingdom of heaven?'),
(26,'Matthew 19:6','Wherefore they are no more twain, but one flesh. What therefore God hath joined together, let not man put asunder.'),
(27,'Exodus 18:9','And Jethro rejoiced for all the goodness which the LORD had done to Israel, whom he had delivered out of the hand of the Egyptians.'),
(28,'Matthew 20:8','So when even was come, the lord of the vineyard saith unto his steward, Call the labourers, and give them [their] hire, beginning from the last unto the first.'),
(29,'Matthew 21:3','And if any [man] say ought unto you, ye shall say, The Lord hath need of them; and straightway he will send them.'),
(30,'Exodus 25:17','And thou shalt make a mercy seat [of] pure gold: two cubits and a half [shall be] the length thereof, and a cubit and a half the breadth thereof.'),
(31,'Matthew 22:18','But Jesus perceived their wickedness, and said, Why tempt ye me, [ye] hypocrites?'),
(32,'Matthew 23:22','And he that shall swear by heaven, sweareth by the throne of God, and by him that sitteth thereon.'),
(33,'Matthew 24:1','And Jesus went out, and departed from the temple: and his disciples came to [him] for to shew him the buildings of the temple.'),
(34,'Exodus 35:1','And Moses gathered all the congregation of the children of Israel together, and said unto them, These [are] the words which the LORD hath commanded, that [ye] should do them.'),
(35,'Matthew 25:11','Afterward came also the other virgins, saying, Lord, Lord, open to us.'),
(36,'Matthew 26:4','And consulted that they might take Jesus by subtilty, and kill [him].'),
(37,'Leviticus 3:1','And if his oblation [be] a sacrifice of peace offering, if he offer [it] of the herd; whether [it be] a male or female, he shall offer it without blemish before the LORD.'),
(38,'Matthew 27:10','And gave them for the potter’s field, as the Lord appointed me.'),
(39,'Matthew 28:2','And, behold, there was a great earthquake: for the angel of the Lord descended from heaven, and came and rolled back the stone from the door, and sat upon it.'),
(40,'Mark 1:3','The voice of one crying in the wilderness, Prepare ye the way of the Lord, make his paths straight.'),
(41,'Leviticus 13:8','And [if] the priest see that, behold, the scab spreadeth in the skin, then the priest shall pronounce him unclean: it [is] a leprosy.'),
(42,'Mark 2:5','When Jesus saw their faith, he said unto the sick of the palsy, Son, thy sins be forgiven thee.'),
(43,'Mark 3:4','And he saith unto them, Is it lawful to do good on the sabbath days, or to do evil? to save life, or to kill? But they held their peace.'),
(44,'Leviticus 21:7','They shall not take a wife [that is] a whore, or profane; neither shall they take a woman put away from her husband: for he [is] holy unto his God.'),
(45,'Mark 4:30','¶ And he said, Whereunto shall we liken the kingdom of God? or with what comparison shall we compare it?'),
(46,'Mark 5:7','And cried with a loud voice, and said, What have I to do with thee, Jesus, [thou] Son of the most high God? I adjure thee by God, that thou torment me not.'),
(47,'Mark 6:4','But Jesus said unto them, A prophet is not without honour, but in his own country, and among his own kin, and in his own house.'),
(48,'Numbers 4:45','These [be] those that were numbered of the families of the sons of Merari, whom Moses and Aaron numbered according to the word of the LORD by the hand of Moses.'),
(49,'Mark 7:8','For laying aside the commandment of God, ye hold the tradition of men, [as] the washing of pots and cups: and many other such like things ye do.'),
(50,'Mark 8:7','And they had a few small fishes: and he blessed, and commanded to set them also before [them].'),
(51,'Numbers 12:2','And they said, Hath the LORD indeed spoken only by Moses? hath he not spoken also by us? And the LORD heard [it].'),
(52,'Mark 9:1','And he said unto them, Verily I say unto you, That there be some of them that stand here, which shall not taste of death, till they have seen the kingdom of God come with power.'),
(53,'Mark 10:5','And Jesus answered and said unto them, For the hardness of your heart he wrote you this precept.'),
(54,'Mark 11:3','And if any man say unto you, Why do ye this? say ye that the Lord hath need of him; and straightway he will send him hither.'),
(55,'Numbers 22:8','And he said unto them, Lodge here this night, and I will bring you word again, as the LORD shall speak unto me: and the princes of Moab abode with Balaam.'),
(56,'Mark 12:9','What shall therefore the lord of the vineyard do? he will come and destroy the husbandmen, and will give the vineyard unto others.'),
(57,'Mark 13:2','And Jesus answering said unto him, Seest thou these great buildings? there shall not be left one stone upon another, that shall not be thrown down.'),
(58,'Numbers 30:1','And Moses spake unto the heads of the tribes concerning the children of Israel, saying, This [is] the thing which the LORD hath commanded.'),
(59,'Mark 14:6','And Jesus said, Let her alone; why trouble ye her? she hath wrought a good work on me.'),
(60,'Mark 15:5','But Jesus yet answered nothing; so that Pilate marvelled.'),
(61,'Mark 16:6','And he saith unto them, Be not affrighted: Ye seek Jesus of Nazareth, which was crucified: he is risen; he is not here: behold the place where they laid him.'),
(62,'Deuteronomy 4:2','Ye shall not add unto the word which I command you, neither shall ye diminish [ought] from it, that ye may keep the commandments of the LORD your God which I command you.'),
(63,'Luke 1:6','And they were both righteous before God, walking in all the commandments and ordinances of the Lord blameless.'),
(64,'Luke 2:9','And, lo, the angel of the Lord came upon them, and the glory of the Lord shone round about them: and they were sore afraid.'),
(65,'Deuteronomy 11:1','Therefore thou shalt love the LORD thy God, and keep his charge, and his statutes, and his judgments, and his commandments, alway.'),
(66,'Luke 3:2','Annas and Caiaphas being the high priests, the word of God came unto John the son of Zacharias in the wilderness.'),
(67,'Luke 4:3','And the devil said unto him, If thou be the Son of God, command this stone that it be made bread.'),
(68,'Luke 5:8','When Simon Peter saw [it], he fell down at Jesus’ knees, saying, Depart from me; for I am a sinful man, O Lord.'),
(69,'Deuteronomy 22:5','¶ The woman shall not wear that which pertaineth unto a man, neither shall a man put on a woman’s garment: for all that do so [are] abomination unto the LORD thy God.'),
(70,'Luke 6:4','How he went into the house of God, and did take and eat the shewbread, and gave also to them that were with him; which it is not lawful to eat but for the priests alone?'),
(71,'Luke 7:3','And when he heard of Jesus, he sent unto him the elders of the Jews, beseeching him that he would come and heal his servant.'),
(72,'Deuteronomy 29:1','These [are] the words of the covenant, which the LORD commanded Moses to make with the children of Israel in the land of Moab, beside the covenant which he made with them in Horeb.'),
(73,'Luke 8:10','And he said, Unto you it is given to know the mysteries of the kingdom of God: but to others in parables; that seeing they might not see, and hearing they might not understand.'),
(74,'Luke 9:2','And he sent them to preach the kingdom of God, and to heal the sick.'),
(75,'Luke 10:1','After these things the Lord appointed other seventy also, and sent them two and two before his face into every city and place, whither he himself would come.'),
(76,'Joshua 5:2','¶ At that time the LORD said unto Joshua, Make thee sharp knives, and circumcise again the children of Israel the second time.'),
(77,'Luke 11:1','And it came to pass, that, as he was praying in a certain place, when he ceased, one of his disciples said unto him, Lord, teach us to pray, as John also taught his disciples.'),
(78,'Luke 12:6','Are not five sparrows sold for two farthings, and not one of them is forgotten before God?'),
(79,'Joshua 13:1','Now Joshua was old [and] stricken in years; and the LORD said unto him, Thou art old [and] stricken in years, and there remaineth yet very much land to be possessed.'),
(80,'Luke 13:2','And Jesus answering said unto them, Suppose ye that these Galilæans were sinners above all the Galilæans, because they suffered such things?'),
(81,'Luke 14:3','And Jesus answering spake unto the lawyers and Pharisees, saying, Is it lawful to heal on the sabbath day?'),
(82,'Joshua 21:2','And they spake unto them at Shiloh in the land of Canaan, saying, The LORD commanded by the hand of Moses to give us cities to dwell in, with the suburbs thereof for our cattle.'),
(83,'Luke 15:10','Likewise, I say unto you, there is joy in the presence of the angels of God over one sinner that repenteth.'),
(84,'Luke 16:3','Then the steward said within himself, What shall I do? for my lord taketh away from me the stewardship: I cannot dig; to beg I am ashamed.'),
(85,'Luke 17:5','And the apostles said unto the Lord, Increase our faith.'),
(86,'Judges 7:7','And the LORD said unto Gideon, By the three hundred men that lapped will I save you, and deliver the Midianites into thine hand: and let all the [other] people go every man unto his place.'),
(87,'Luke 18:6','And the Lord said, Hear what the unjust judge saith.'),
(88,'Luke 19:1','And [Jesus] entered and passed through Jericho.'),
(89,'Judges 14:4','But his father and his mother knew not that it [was] of the LORD, that he sought an occasion against the Philistines: for at that time the Philistines had dominion over Israel.'),
(90,'Luke 20:8','And Jesus said unto them, Neither tell I you by what authority I do these things.'),
(91,'Luke 21:4','For all these have of their abundance cast in unto the offerings of God: but she of her penury hath cast in all the living that she had.'),
(92,'Luke 22:16','For I say unto you, I will not any more eat thereof, until it be fulfilled in the kingdom of God.'),
(93,'Ruth 4:12','And let thy house be like the house of Pharez, whom Tamar bare unto Judah, of the seed which the LORD shall give thee of this young woman.'),
(94,'Luke 23:20','Pilate therefore, willing to release Jesus, spake again to them.'),
(95,'Luke 24:3','And they entered in, and found not the body of the Lord Jesus.'),
(96,'1 Samuel 7:1','And the men of Kirjath-jearim came, and fetched up the ark of the LORD, and brought it into the house of Abinadab in the hill, and sanctified Eleazar his son to keep the ark of the LORD.'),
(97,'John 1:1','In the beginning was the Word, and the Word was with God, and the Word was God.'),
(98,'John 2:2','And both Jesus was called, and his disciples, to the marriage.'),
(99,'John 3:2','The same came to Jesus by night, and said unto him, Rabbi, we know that thou art a teacher come from God: for no man can do these miracles that thou doest, except God be with him.'),
(100,'1 Samuel 17:36','Thy servant slew both the lion and the bear: and this uncircumcised Philistine shall be as one of them, seeing he hath defied the armies of the living God.'),
(101,'John 4:6','Now Jacob’s well was there. Jesus therefore, being wearied with [his] journey, sat thus on the well: [and] it was about the sixth hour.'),
(102,'John 5:1','After this there was a feast of the Jews; and Jesus went up to Jerusalem.'),
(103,'1 Samuel 25:6','And thus shall ye say to him that liveth [in prosperity], Peace [be] both to thee, and peace [be] to thine house, and peace [be] unto all that thou hast.'),
(104,'John 6:1','After these things Jesus went over the sea of Galilee, which is [the sea] of Tiberias.'),
(105,'John 7:1','After these things Jesus walked in Galilee: for he would not walk in Jewry, because the Jews sought to kill him.'),
(106,'John 8:6','This they said, tempting him, that they might have to accuse him. But Jesus stooped down, and with [his] finger wrote on the ground, [ as though he heard them not].'),
(107,'2 Samuel 4:1','And when Saul’s son heard that Abner was dead in Hebron, his hands were feeble, and all the Israelites were troubled.'),
(108,'John 9:1','And as [Jesus] passed by, he saw a man which was blind from [his] birth.'),
(109,'John 10:6','This parable spake Jesus unto them: but they understood not what things they were which he spake unto them.'),
(110,'2 Samuel 12:1','And the LORD sent Nathan unto David. And he came unto him, and said unto him, There were two men in one city; the one rich, and the other poor.'),
(111,'John 11:3','Therefore his sisters sent unto him, saying, Lord, behold, he whom thou lovest is sick.'),
(112,'John 12:1','Then Jesus six days before the passover came to Bethany, where Lazarus was which had been dead, whom he raised from the dead.'),
(113,'John 13:6','Then cometh he to Simon Peter: and Peter saith unto him, Lord, dost thou wash my feet?'),
(114,'2 Samuel 22:3','The God of my rock; in him will I trust: [he is] my shield, and the horn of my salvation, my high tower, and my refuge, my saviour; thou savest me from violence.'),
(115,'John 14:1','Let not your heart be troubled: ye believe in God, believe also in me.'),
(116,'John 15:9','As the Father hath loved me, so have I loved you: continue ye in my love.'),
(117,'1 Kings 6:2','And the house which king Solomon built for the LORD, the length thereof [was] threescore cubits, and the breadth thereof twenty [cubits], and the height thereof thirty cubits.'),
(118,'John 16:2','They shall put you out of the synagogues: yea, the time cometh, that whosoever killeth you will think that he doeth God service.'),
(119,'John 17:3','And this is life eternal, that they might know thee the only true God, and Jesus Christ, whom thou hast sent.'),
(120,'John 18:1','When Jesus had spoken these words, he went forth with his disciples over the brook Cedron, where was a garden, into the which he entered, and his disciples.'),
(121,'1 Kings 16:13','For all the sins of Baasha, and the sins of Elah his son, by which they sinned, and by which they made Israel to sin, in provoking the LORD God of Israel to anger with their vanities.'),
(122,'John 19:1','Then Pilate therefore took Jesus, and scourged [him].'),
(123,'John 20:12','And seeth two angels in white sitting, the one at the head, and the other at the feet, where the body of Jesus had lain.'),
(124,'2 Kings 2:1','And it came to pass, when the LORD would take up Elijah into heaven by a whirlwind, that Elijah went with Elisha from Gilgal.'),
(125,'John 21:1','After these things Jesus shewed himself again to the disciples at the sea of Tiberias; and on this wise shewed he [himself].'),
(126,'Acts 1:6','When they therefore were come together, they asked of him, saying, Lord, wilt thou at this time restore again the kingdom to Israel?'),
(127,'Acts 2:11','Cretes and Arabians, we do hear them speak in our tongues the wonderful works of God.'),
(128,'2 Kings 12:2','And Jehoash did [that which was] right in the sight of the LORD all his days wherein Jehoiada the priest instructed him.'),
(129,'Acts 3:6','Then Peter said, Silver and gold have I none; but such as I have give I thee: In the name of Jesus Christ of Nazareth rise up and walk.'),
(130,'Acts 4:2','Being grieved that they taught the people, and preached through Jesus the resurrection from the dead.'),
(131,'2 Kings 19:1','And it came to pass, when king Hezekiah heard [it], that he rent his clothes, and covered himself with sackcloth, and went into the house of the LORD.'),
(132,'Acts 5:4','Whiles it remained, was it not thine own? and after it was sold, was it not in thine own power? why hast thou conceived this thing in thine heart? thou hast not lied unto men, but unto God.'),
(133,'Acts 6:2','Then the twelve called the multitude of the disciples [unto them], and said, It is not reason that we should leave the word of God, and serve tables.'),
(134,'1 Chronicles 2:2','Dan, Joseph, and Benjamin, Naphtali, Gad, and Asher.'),
(135,'Acts 7:6','And God spake on this wise, That his seed should sojourn in a strange land; and that they should bring them into bondage, and entreat [them] evil four hundred years.'),
(136,'Acts 8:10','To whom they all gave heed, from the least to the greatest, saying, This man is the great power of God.'),
(137,'Acts 9:5','And he said, Who art thou, Lord? And the Lord said, I am Jesus whom thou persecutest: [it is] hard for thee to kick against the pricks.'),
(138,'1 Chronicles 12:22','For at [that] time day by day there came to David to help him, until [it was] a great host, like the host of God.'),
(139,'Acts 10:2','[A] devout [man], and one that feared God with all his house, which gave much alms to the people, and prayed to God alway.'),
(140,'Acts 11:1','And the apostles and brethren that were in Judæa heard that the Gentiles had also received the word of God.'),
(141,'1 Chronicles 20:5','And there was war again with the Philistines; and Elhanan the son of Jair slew Lahmi the brother of Goliath the Gittite, whose spear staff [was] like a weaver’s beam.'),
(142,'Acts 12:5','Peter therefore was kept in prison: but prayer was made without ceasing of the church unto God for him.'),
(143,'Acts 13:2','As they ministered to the Lord, and fasted, the Holy Ghost said, Separate me Barnabas and Saul for the work whereunto I have called them.'),
(144,'Acts 14:3','Long time therefore abode they speaking boldly in the Lord, which gave testimony unto the word of his grace, and granted signs and wonders to be done by their hands.'),
(145,'2 Chronicles 1:1','And Solomon the son of David was strengthened in his kingdom, and the LORD his God [was] with him, and magnified him exceedingly.'),
(146,'Acts 15:4','And when they were come to Jerusalem, they were received of the church, and [of] the apostles and elders, and they declared all things that God had done with them.'),
(147,'Acts 16:5','And so were the churches established in the faith, and increased in number daily.'),
(148,'2 Chronicles 9:7','Happy [are] thy men, and happy [are] these thy servants, which stand continually before thee, and hear thy wisdom.'),
(149,'Acts 17:3','Opening and alleging, that Christ must needs have suffered, and risen again from the dead; and that this Jesus, whom I preach unto you, is Christ.'),
(150,'Acts 18:5','And when Silas and Timotheus were come from Macedonia, Paul was pressed in the spirit, and testified to the Jews [that] Jesus [was] Christ.'),
(151,'Acts 19:4','Then said Paul, John verily baptized with the baptism of repentance, saying unto the people, that they should believe on him which should come after him, that is, on Christ Jesus.'),
(152,'2 Chronicles 19:1','And Jehoshaphat the king of Judah returned to his house in peace to Jerusalem.'),
(153,'Acts 20:21','Testifying both to the Jews, and also to the Greeks, repentance toward God, and faith toward our Lord Jesus Christ.'),
(154,'Acts 21:13','Then Paul answered, What mean ye to weep and to break mine heart? for I am ready not to be bound only, but also to die at Jerusalem for the name of the Lord Jesus.'),
(155,'2 Chronicles 26:4','And he did [that which was] right in the sight of the LORD, according to all that his father Amaziah did.'),
(156,'Acts 22:8','And I answered, Who art thou, Lord? And he said unto me, I am Jesus of Nazareth, whom thou persecutest.'),
(157,'Acts 23:1','And Paul, earnestly beholding the council, said, Men [and] brethren, I have lived in all good conscience before God until this day.'),
(158,'Acts 24:15','And have hope toward God, which they themselves also allow, that there shall be a resurrection of the dead, both of the just and unjust.'),
(159,'Ezra 1:2','Thus saith Cyrus king of Persia, The LORD God of heaven hath given me all the kingdoms of the earth; and he hath charged me to build him an house at Jerusalem, which [is] in Judah.'),
(160,'Acts 25:19','But had certain questions against him of their own superstition, and of one Jesus, which was dead, whom Paul affirmed to be alive.'),
(161,'Acts 26:7','Unto which [promise] our twelve tribes, instantly serving [God] day and night, hope to come. For which hope’s sake, king Agrippa, I am accused of the Jews.'),
(162,'Ezra 8:23','So we fasted and besought our God for this: and he was intreated of us.'),
(163,'Acts 27:20','And when neither sun nor stars in many days appeared, and no small tempest lay on [us], all hope that we should be saved was then taken away.'),
(164,'Acts 28:15','And from thence, when the brethren heard of us, they came to meet us as far as Appii forum, and The three taverns: whom when Paul saw, he thanked God, and took courage.'),
(165,'Romans 1:7','To all that be in Rome, beloved of God, called [to be] saints: Grace to you and peace from God our Father, and the Lord Jesus Christ.'),
(166,'Nehemiah 8:8','So they read in the book in the law of God distinctly, and gave the sense, and caused [them] to understand the reading.'),
(167,'Romans 2:2','But we are sure that the judgment of God is according to truth against them which commit such things.'),
(168,'Romans 3:2','Much every way: chiefly, because that unto them were committed the oracles of God.'),
(169,'Esther 3:1','After these things did king Ahasuerus promote Haman the son of Hammedatha the Agagite, and advanced him, and set his seat above all the princes that [were] with him.'),
(170,'Romans 4:2','For if Abraham were justified by works, he hath [whereof] to glory; but not before God.'),
(171,'Romans 5:2','By whom also we have access by faith into this grace wherein we stand, and rejoice in hope of the glory of God.'),
(172,'Romans 6:1','What shall we say then? Shall we continue in sin, that grace may abound?'),
(173,'Job 3:4','Let that day be darkness; let not God regard it from above, neither let the light shine upon it.'),
(174,'Romans 7:7','What shall we say then? [Is] the law sin? God forbid. Nay, I had not known sin, but by the law: for I had not known lust, except the law had said, Thou shalt not covet.'),
(175,'Romans 8:1','[There is] therefore now no condemnation to them which are in Christ Jesus, who walk not after the flesh, but after the Spirit.'),
(176,'Job 11:3','Should thy lies make men hold their peace? and when thou mockest, shall no man make thee ashamed?'),
(177,'Romans 9:5','Whose [are] the fathers, and of whom as concerning the flesh Christ [came], who is over all, God blessed for ever. Amen.'),
(178,'Romans 10:1','Brethren, my heart’s desire and prayer to God for Israel is, that they might be saved.'),
(179,'Romans 11:1','I say then, Hath God cast away his people? God forbid. For I also am an Israelite, of the seed of Abraham, [of] the tribe of Benjamin.'),
(180,'Job 21:9','Their houses [are] safe from fear, neither [is] the rod of God upon them.'),
(181,'Romans 12:1','I beseech you therefore, brethren, by the mercies of God, that ye present your bodies a living sacrifice, holy, acceptable unto God, [which is] your reasonable service.'),
(182,'Romans 13:1','Let every soul be subject unto the higher powers. For there is no power but of God: the powers that be are ordained of God.'),
(183,'Job 29:10','The nobles held their peace, and their tongue cleaved to the roof of their mouth.'),
(184,'Romans 14:1','Him that is weak in the faith receive ye, [but] not to doubtful disputations.'),
(185,'Romans 15:4','For whatsoever things were written aforetime were written for our learning, that we through patience and comfort of the scriptures might have hope.'),
(186,'Job 36:2','Suffer me a little, and I will shew thee that [I have] yet to speak on God’s behalf.'),
(187,'Romans 16:2','That ye receive her in the Lord, as becometh saints, and that ye assist her in whatsoever business she hath need of you: for she hath been a succourer of many, and of myself also.'),
(188,'1 Corinthians 1:3','Grace [be] unto you, and peace, from God our Father, and [from] the Lord Jesus Christ.'),
(189,'1 Corinthians 2:1','And I, brethren, when I came to you, came not with excellency of speech or of wisdom, declaring unto you the testimony of God.'),
(190,'Psalms 5:1','To the chief Musician upon Nehiloth, A Psalm of David. Give ear to my words, O LORD, consider my meditation.'),
(191,'1 Corinthians 3:5','Who then is Paul, and who [is] Apollos, but ministers by whom ye believed, even as the Lord gave to every man?'),
(192,'1 Corinthians 4:1','Let a man so account of us, as of the ministers of Christ, and stewards of the mysteries of God.'),
(193,'Psalms 12:1','To the chief Musician upon Sheminith, A Psalm of David. Help, LORD; for the godly man ceaseth; for the faithful fail from among the children of men.'),
(194,'1 Corinthians 5:5','To deliver such an one unto Satan for the destruction of the flesh, that the spirit may be saved in the day of the Lord Jesus.'),
(195,'1 Corinthians 6:10','Nor thieves, nor covetous, nor drunkards, nor revilers, nor extortioners, shall inherit the kingdom of God.'),
(196,'1 Corinthians 7:7','For I would that all men were even as I myself. But every man hath his proper gift of God, one after this manner, and another after that.'),
(197,'Psalms 22:1','To the chief Musician upon Aijeleth Shahar, A Psalm of David. My God, my God, why hast thou forsaken me? [why art thou so] far from helping me, [and from] the words of my roaring?'),
(198,'1 Corinthians 8:3','But if any man love God, the same is known of him.'),
(199,'1 Corinthians 9:1','Am I not an apostle? am I not free? have I not seen Jesus Christ our Lord? are not ye my work in the Lord?'),
(200,'Psalms 30:1','A Psalm [and] Song [at] the dedication of the house of David. I will extol thee, O LORD; for thou hast lifted me up, and hast not made my foes to rejoice over me.'),
(201,'1 Corinthians 10:5','But with many of them God was not well pleased: for they were overthrown in the wilderness.'),
(202,'1 Corinthians 11:3','But I would have you know, that the head of every man is Christ; and the head of the woman [is] the man; and the head of Christ [is] God.'),
(203,'1 Corinthians 12:3','Wherefore I give you to understand, that no man speaking by the Spirit of God calleth Jesus accursed: and [that] no man can say that Jesus is the Lord, but by the Holy Ghost.'),
(204,'Psalms 40:1','To the chief Musician, A Psalm of David. I waited patiently for the LORD; and he inclined unto me, and heard my cry.'),
(205,'1 Corinthians 13:2','And though I have [the gift of] prophecy, and understand all mysteries, and all knowledge; and though I have all faith, so that I could remove mountains, and have not charity, I am nothing.'),
(206,'1 Corinthians 14:2','For he that speaketh in an [unknown] tongue speaketh not unto men, but unto God: for no man understandeth [him]; howbeit in the spirit he speaketh mysteries.'),
(207,'Psalms 48:1','A Song [and] Psalm for the sons of Korah. Great [is] the LORD, and greatly to be praised in the city of our God, [in] the mountain of his holiness.'),
(208,'1 Corinthians 15:9','For I am the least of the apostles, that am not meet to be called an apostle, because I persecuted the church of God.'),
(209,'1 Corinthians 16:2','Upon the first [day] of the week let every one of you lay by him in store, as [God] hath prospered him, that there be no gatherings when I come.'),
(210,'2 Corinthians 1:2','Grace [be] to you and peace from God our Father, and [from] the Lord Jesus Christ.'),
(211,'Psalms 58:1','To the chief Musician, Al-taschith, Michtam of David. Do ye indeed speak righteousness, O congregation? do ye judge uprightly, O ye sons of men?'),
(212,'2 Corinthians 2:4','For out of much affliction and anguish of heart I wrote unto you with many tears; not that ye should be grieved, but that ye might know the love which I have more abundantly unto you.'),
(213,'2 Corinthians 3:9','For if the ministration of condemnation [be] glory, much more doth the ministration of righteousness exceed in glory.'),
(214,'Psalms 66:3','Say unto God, How terrible [art thou in] thy works! through the greatness of thy power shall thine enemies submit themselves unto thee.'),
(215,'2 Corinthians 4:4','In whom the god of this world hath blinded the minds of them which believe not, lest the light of the glorious gospel of Christ, who is the image of God, should shine unto them.'),
(216,'2 Corinthians 5:1','For we know that if our earthly house of [this] tabernacle were dissolved, we have a building of God, an house not made with hands, eternal in the heavens.'),
(217,'2 Corinthians 6:1','We then, [as] workers together [with him], beseech [you] also that ye receive not the grace of God in vain.'),
(218,'Psalms 76:1','To the chief Musician on Neginoth, A Psalm [or] Song of Asaph. In Judah [is] God known: his name [is] great in Israel.'),
(219,'2 Corinthians 7:1','Having therefore these promises, dearly beloved, let us cleanse ourselves from all filthiness of the flesh and spirit, perfecting holiness in the fear of God.'),
(220,'2 Corinthians 8:5','And [this they did], not as we hoped, but first gave their own selves to the Lord, and unto us by the will of God.'),
(221,'Psalms 83:1','A Song [or] Psalm of Asaph. Keep not thou silence, O God: hold not thy peace, and be not still, O God.'),
(222,'2 Corinthians 9:7','Every man according as he purposeth in his heart, [so let him give]; not grudgingly, or of necessity: for God loveth a cheerful giver.'),
(223,'2 Corinthians 10:13','But we will not boast of things without [our] measure, but according to the measure of the rule which God hath distributed to us, a measure to reach even unto you.'),
(224,'2 Corinthians 11:1','Would to God ye could bear with me a little in [my] folly: and indeed bear with me.'),
(225,'Psalms 94:1','O LORD God, to whom vengeance belongeth; O God, to whom vengeance belongeth, shew thyself.'),
(226,'2 Corinthians 12:1','It is not expedient for me doubtless to glory. I will come to visions and revelations of the Lord.'),
(227,'2 Corinthians 13:4','For though he was crucified through weakness, yet he liveth by the power of God. For we also are weak in him, but we shall live with him by the power of God toward you.'),
(228,'Psalms 101:1','A Psalm of David. I will sing of mercy and judgment: unto thee, O LORD, will I sing.'),
(229,'Galatians 1:10','For do I now persuade men, or God? or do I seek to please men? for if I yet pleased men, I should not be the servant of Christ.'),
(230,'Galatians 2:17','But if, while we seek to be justified by Christ, we ourselves also are found sinners, [is] therefore Christ the minister of sin? God forbid.'),
(231,'Galatians 3:1','O foolish Galatians, who hath bewitched you, that ye should not obey the truth, before whose eyes Jesus Christ hath been evidently set forth, crucified among you?'),
(232,'Psalms 111:1','Praise ye the LORD. I will praise the LORD with [my] whole heart, in the assembly of the upright, and [in] the congregation.'),
(233,'Galatians 4:6','And because ye are sons, God hath sent forth the Spirit of his Son into your hearts, crying, Abba, Father.'),
(234,'Galatians 5:4','Christ is become of no effect unto you, whosoever of you are justified by the law; ye are fallen from grace.'),
(235,'Psalms 119:1','Blessed [are] the undefiled in the way, who walk in the law of the LORD.'),
(236,'Galatians 6:7','Be not deceived; God is not mocked: for whatsoever a man soweth, that shall he also reap.'),
(237,'Ephesians 1:2','Grace [be] to you, and peace, from God our Father, and [from] the Lord Jesus Christ.'),
(238,'Psalms 127:1','A Song of degrees for Solomon. Except the LORD build the house, they labour in vain that build it: except the LORD keep the city, the watchman waketh [but] in vain.'),
(239,'Ephesians 2:7','That in the ages to come he might shew the exceeding riches of his grace in [his] kindness toward us through Christ Jesus.'),
(240,'Ephesians 3:7','Whereof I was made a minister, according to the gift of the grace of God given unto me by the effectual working of his power.'),
(241,'Ephesians 4:3','Endeavouring to keep the unity of the Spirit in the bond of peace.'),
(242,'Psalms 137:4','How shall we sing the LORD’s song in a strange land?'),
(243,'Ephesians 5:2','And walk in love, as Christ also hath loved us, and hath given himself for us an offering and a sacrifice to God for a sweetsmelling savour.'),
(244,'Ephesians 6:1','Children, obey your parents in the Lord: for this is right.'),
(245,'Psalms 145:1','David’s [Psalm] of praise. I will extol thee, my God, O king; and I will bless thy name for ever and ever.'),
(246,'Philippians 1:2','Grace [be] unto you, and peace, from God our Father, and [from] the Lord Jesus Christ.'),
(247,'Philippians 2:2','Fulfil ye my joy, that ye be likeminded, having the same love, [being] of one accord, of one mind.'),
(248,'Philippians 3:1','Finally, my brethren, rejoice in the Lord. To write the same things to you, to me indeed [is] not grievous, but for you [it is] safe.'),
(249,'Proverbs 5:18','Let thy fountain be blessed: and rejoice with the wife of thy youth.'),
(250,'Philippians 4:1','Therefore, my brethren dearly beloved and longed for, my joy and crown, so stand fast in the Lord, [my] dearly beloved.'),
(251,'Colossians 1:2','To the saints and faithful brethren in Christ which are at Colosse: Grace [be] unto you, and peace, from God our Father and the Lord Jesus Christ.'),
(252,'Proverbs 12:2','A good [man] obtaineth favour of the LORD: but a man of wicked devices will he condemn.'),
(253,'Colossians 2:3','In whom are hid all the treasures of wisdom and knowledge.'),
(254,'Colossians 3:1','If ye then be risen with Christ, seek those things which are above, where Christ sitteth on the right hand of God.'),
(255,'Colossians 4:5','Walk in wisdom toward them that are without, redeeming the time.'),
(256,'Proverbs 23:4','Labour not to be rich: cease from thine own wisdom.'),
(257,'1 Thessalonians 1:4','Knowing, brethren beloved, your election of God.'),
(258,'1 Thessalonians 2:2','But even after that we had suffered before, and were shamefully entreated, as ye know, at Philippi, we were bold in our God to speak unto you the gospel of God with much contention.'),
(259,'Proverbs 30:3','I neither learned wisdom, nor have the knowledge of the holy.'),
(260,'1 Thessalonians 3:5','For this cause, when I could no longer forbear, I sent to know your faith, lest by some means the tempter have tempted you, and our labour be in vain.'),
(261,'1 Thessalonians 4:1','Furthermore then we beseech you, brethren, and exhort [you] by the Lord Jesus, that as ye have received of us how ye ought to walk and to please God, [ so] ye would abound more and more.'),
(262,'1 Thessalonians 5:2','For yourselves know perfectly that the day of the Lord so cometh as a thief in the night.'),
(263,'Ecclesiastes 9:4','¶ For to him that is joined to all the living there is hope: for a living dog is better than a dead lion.'),
(264,'2 Thessalonians 1:2','Grace unto you, and peace, from God our Father and the Lord Jesus Christ.'),
(265,'2 Thessalonians 2:4','Who opposeth and exalteth himself above all that is called God, or that is worshipped; so that he as God sitteth in the temple of God, shewing himself that he is God.'),
(266,'Song of Solomon 5:8','I charge you, O daughters of Jerusalem, if ye find my beloved, that ye tell him, that I [am] sick of love.'),
(267,'2 Thessalonians 3:2','And that we may be delivered from unreasonable and wicked men: for all [men] have not faith.'),
(268,'1 Timothy 1:2','Unto Timothy, [my] own son in the faith: Grace, mercy, [and] peace, from God our Father and Jesus Christ our Lord.'),
(269,'1 Timothy 2:7','Where unto I am ordained a preacher, and an apostle, (I speak the truth in Christ, [and] lie not;) a teacher of the Gentiles in faith and verity.'),
(270,'Isaiah 7:7','Thus saith the Lord GOD, It shall not stand, neither shall it come to pass.'),
(271,'1 Timothy 3:9','Holding the mystery of the faith in a pure conscience.'),
(272,'1 Timothy 4:3','Forbidding to marry, [and commanding] to abstain from meats, which God hath created to be received with thanksgiving of them which believe and know the truth.'),
(273,'Isaiah 15:2','He is gone up to Bajith, and to Dibon, the high places, to weep: Moab shall howl over Nebo, and over Medeba: on all their heads [shall be] baldness, [and] every beard cut off.'),
(274,'1 Timothy 5:4','But if any widow have children or nephews, let them learn first to shew piety at home, and to requite their parents: for that is good and acceptable before God.'),
(275,'1 Timothy 6:1','Let as many servants as are under the yoke count their own masters worthy of all honour, that the name of God and [his] doctrine be not blasphemed.'),
(276,'2 Timothy 1:2','To Timothy, [my] dearly beloved son: Grace, mercy, [and] peace, from God the Father and Christ Jesus our Lord.'),
(277,'Isaiah 25:1','O LORD, thou [art] my God; I will exalt thee, I will praise thy name; for thou hast done wonderful [things; thy] counsels of old [are] faithfulness [and] truth.'),
(278,'2 Timothy 2:1','Thou therefore, my son, be strong in the grace that is in Christ Jesus.'),
(279,'2 Timothy 3:8','Now as Jannes and Jambres withstood Moses, so do these also resist the truth: men of corrupt minds, reprobate concerning the faith.'),
(280,'Isaiah 33:2','O LORD, be gracious unto us; we have waited for thee: be thou their arm every morning, our salvation also in the time of trouble.'),
(281,'2 Timothy 4:16','At my first answer no man stood with me, but all [men] forsook me: [I pray God] that it may not be laid to their charge.'),
(282,'Titus 1:4','To Titus, [mine] own son after the common faith: Grace, mercy, [and] peace, from God the Father and the Lord Jesus Christ our Saviour.'),
(283,'Titus 2:2','That the aged men be sober, grave, temperate, sound in faith, in charity, in patience.'),
(284,'Isaiah 43:1','But now thus saith the LORD that created thee, O Jacob, and he that formed thee, O Israel, Fear not: for I have redeemed thee, I have called [thee] by thy name; thou [art] mine.'),
(285,'Titus 3:7','That being justified by his grace, we should be made heirs according to the hope of eternal life.'),
(286,'Philemon 1:3','Grace to you, and peace, from God our Father and the Lord Jesus Christ.'),
(287,'Isaiah 50:5','¶ The Lord GOD hath opened mine ear, and I was not rebellious, neither turned away back.'),
(288,'Hebrews 1:6','And again, when he bringeth in the firstbegotten into the world, he saith, And let all the angels of God worship him.'),
(289,'Hebrews 2:4','God also bearing [them] witness, both with signs and wonders, and with divers miracles, and gifts of the Holy Ghost, according to his own will?'),
(290,'Isaiah 58:8','¶ Then shall thy light break forth as the morning, and thine health shall spring forth speedily: and thy righteousness shall go before thee; the glory of the LORD shall be thy rereward.'),
(291,'Hebrews 3:4','For every house is builded by some [man]; but he that built all things [is] God.'),
(292,'Hebrews 4:2','For unto us was the gospel preached, as well as unto them: but the word preached did not profit them, not being mixed with faith in them that heard [it].'),
(293,'Hebrews 5:4','And no man taketh this honour unto himself, but he that is called of God, as [was] Aaron.'),
(294,'Jeremiah 2:3','Israel [was] holiness unto the LORD, [and] the firstfruits of his increase: all that devour him shall offend; evil shall come upon them, saith the LORD.'),
(295,'Hebrews 6:6','If they shall fall away, to renew them again unto repentance; seeing they crucify to themselves the Son of God afresh, and put [him] to an open shame.'),
(296,'Hebrews 7:3','Without father, without mother, without descent, having neither beginning of days, nor end of life; but made like unto the Son of God; abideth a priest continually.'),
(297,'Jeremiah 10:2','Thus saith the LORD, Learn not the way of the heathen, and be not dismayed at the signs of heaven; for the heathen are dismayed at them.'),
(298,'Hebrews 8:2','A minister of the sanctuary, and of the true tabernacle, which the Lord pitched, and not man.'),
(299,'Hebrews 9:6','Now when these things were thus ordained, the priests went always into the first tabernacle, accomplishing the service [of God].'),
(300,'Hebrews 10:7','Then said I, Lo, I come (in the volume of the book it is written of me,) to do thy will, O God.'),
(301,'Jeremiah 20:1','Now Pashur the son of Immer the priest, who [was] also chief governor in the house of the LORD, heard that Jeremiah prophesied these things.'),
(302,'Hebrews 11:1','Now faith is the substance of things hoped for, the evidence of things not seen.'),
(303,'Hebrews 12:6','For whom the Lord loveth he chasteneth, and scourgeth every son whom he receiveth.'),
(304,'Jeremiah 28:2','Thus speaketh the LORD of hosts, the God of Israel, saying, I have broken the yoke of the king of Babylon.'),
(305,'Hebrews 13:4','Marriage [is] honourable in all, and the bed undefiled: but whoremongers and adulterers God will judge.'),
(306,'James 1:1','James, a servant of God and of the Lord Jesus Christ, to the twelve tribes which are scattered abroad, greeting.'),
(307,'James 2:1','My brethren, have not the faith of our Lord Jesus Christ, [the Lord] of glory, with respect of persons.'),
(308,'Jeremiah 38:3','Thus saith the LORD, This city shall surely be given into the hand of the king of Babylon’s army, which shall take it.'),
(309,'James 3:9','Therewith bless we God, even the Father; and therewith curse we men, which are made after the similitude of God.'),
(310,'James 4:4','Ye adulterers and adulteresses, know ye not that the friendship of the world is enmity with God? whosoever therefore will be a friend of the world is the enemy of God.'),
(311,'Jeremiah 46:5','Wherefore have I seen them dismayed [and] turned away back? and their mighty ones are beaten down, and are fled apace, and look not back: [for] fear [was] round about, saith the LORD.'),
(312,'James 5:8','Be ye also patient; stablish your hearts: for the coming of the Lord draweth nigh.'),
(313,'1 Peter 1:5','Who are kept by the power of God through faith unto salvation ready to be revealed in the last time.'),
(314,'1 Peter 2:3','If so be ye have tasted that the Lord [is] gracious.'),
(315,'Lamentations 4:11','The LORD hath accomplished his fury; he hath poured out his fierce anger, and hath kindled a fire in Zion, and it hath devoured the foundations thereof.'),
(316,'1 Peter 3:4','But [let it be] the hidden man of the heart, in that which is not corruptible, [even the ornament] of a meek and quiet spirit, which is in the sight of God of great price.'),
(317,'1 Peter 4:2','That he no longer should live the rest of [his] time in the flesh to the lusts of men, but to the will of God.'),
(318,'Ezekiel 6:7','And the slain shall fall in the midst of you, and ye shall know that I [am] the LORD.'),
(319,'1 Peter 5:3','Neither as being lords over [God’s] heritage, but being ensamples to the flock.'),
(320,'2 Peter 1:8','For if these things be in you, and abound, they make [you that ye shall] neither [be] barren nor unfruitful in the knowledge of our Lord Jesus Christ.'),
(321,'2 Peter 2:11','Whereas angels, which are greater in power and might, bring not railing accusation against them before the Lord.'),
(322,'Ezekiel 17:19','Therefore thus saith the Lord GOD; [As] I live, surely mine oath that he hath despised, and my covenant that he hath broken, even it will I recompense upon his own head.'),
(323,'2 Peter 3:8','But, beloved, be not ignorant of this one thing, that one day [is] with the Lord as a thousand years, and a thousand years as one day.'),
(324,'1 John 1:3','That which we have seen and heard declare we unto you, that ye also may have fellowship with us: and truly our fellowship [is] with the Father, and with his Son Jesus Christ.'),
(325,'Ezekiel 24:6','¶ Wherefore thus saith the Lord GOD; Woe to the bloody city, to the pot whose scum [is] therein, and whose scum is not gone out of it! bring it out piece by piece; let no lot fall upon it.'),
(326,'1 John 2:5','But whoso keepeth his word, in him verily is the love of God perfected: hereby know we that we are in him.'),
(327,'1 John 3:1','Behold, what manner of love the Father hath bestowed upon us, that we should be called the sons of God: therefore the world knoweth us not, because it knew him not.'),
(328,'1 John 4:1','Beloved, believe not every spirit, but try the spirits whether they are of God: because many false prophets are gone out into the world.'),
(329,'Ezekiel 34:11','¶ For thus saith the Lord GOD; Behold, I, [even] I, will both search my sheep, and seek them out.'),
(330,'1 John 5:1','Whosoever believeth that Jesus is the Christ is born of God: and every one that loveth him that begat loveth him also that is begotten of him.'),
(331,'2 John 1:3','Grace be with you, mercy, [and] peace, from God the Father, and from the Lord Jesus Christ, the Son of the Father, in truth and love.'),
(332,'Ezekiel 42:2','Before the length of an hundred cubits [was] the north door, and the breadth [was] fifty cubits.'),
(333,'3 John 1:1','The elder unto the wellbeloved Gaius, whom I love in the truth.'),
(334,'Jude 1:2','Mercy unto you, and peace, and love, be multiplied.'),
(335,'Revelation 1:2','Who bare record of the word of God, and of the testimony of Jesus Christ, and of all things that he saw.'),
(336,'Daniel 4:1','Nebuchadnezzar the king, unto all people, nations, and languages, that dwell in all the earth; Peace be multiplied unto you.'),
(337,'Revelation 2:4','Nevertheless I have [somewhat] against thee, because thou hast left thy first love.'),
(338,'Revelation 3:2','Be watchful, and strengthen the things which remain, that are ready to die: for I have not found thy works perfect before God.'),
(339,'Daniel 12:3','And they that be wise shall shine as the brightness of the firmament; and they that turn many to righteousness as the stars for ever and ever.'),
(340,'Revelation 4:5','And out of the throne proceeded lightnings and thunderings and voices: and [there were] seven lamps of fire burning before the throne, which are the seven Spirits of God.'),
(341,'Revelation 5:10','And hast made us unto our God kings and priests: and we shall reign on the earth.'),
(342,'Hosea 7:10','And the pride of Israel testifieth to his face: and they do not return to the LORD their God, nor seek him for all this.'),
(343,'Revelation 6:10','And they cried with a loud voice, saying, How long, O Lord, holy and true, dost thou not judge and avenge our blood on them that dwell on the earth?'),
(344,'Revelation 7:3','Saying, Hurt not the earth, neither the sea, nor the trees, till we have sealed the servants of our God in their foreheads.'),
(345,'Revelation 8:2','And I saw the seven angels which stood before God; and to them were given seven trumpets.'),
(346,'Amos 1:2','And he said, The LORD will roar from Zion, and utter his voice from Jerusalem; and the habitations of the shepherds shall mourn, and the top of Carmel shall wither.'),
(347,'Revelation 9:4','And it was commanded them that they should not hurt the grass of the earth, neither any green thing, neither any tree; but only those men which have not the seal of God in their foreheads.'),
(348,'Revelation 10:7','But in the days of the voice of the seventh angel, when he shall begin to sound, the mystery of God should be finished, as he hath declared to his servants the prophets.'),
(349,'Amos 8:1','Thus hath the Lord GOD shewed unto me: and behold a basket of summer fruit.'),
(350,'Revelation 11:1','And there was given me a reed like unto a rod: and the angel stood, saying, Rise, and measure the temple of God, and the altar, and them that worship therein.'),
(351,'Revelation 12:5','And she brought forth a man child, who was to rule all nations with a rod of iron: and her child was caught up unto God, and [to] his throne.'),
(352,'Revelation 13:6','And he opened his mouth in blasphemy against God, to blaspheme his name, and his tabernacle, and them that dwell in heaven.'),
(353,'Micah 4:4','But they shall sit every man under his vine and under his fig tree; and none shall make [them] afraid: for the mouth of the LORD of hosts hath spoken [it].'),
(354,'Revelation 14:5','And in their mouth was found no guile: for they are without fault before the throne of God.'),
(355,'Revelation 15:1','And I saw another sign in heaven, great and marvellous, seven angels having the seven last plagues; for in them is filled up the wrath of God.'),
(356,'Habakkuk 2:2','And the LORD answered me, and said, Write the vision, and make [it] plain upon tables, that he may run that readeth it.'),
(357,'Revelation 16:1','And I heard a great voice out of the temple saying to the seven angels, Go your ways, and pour out the vials of the wrath of God upon the earth.'),
(358,'Revelation 17:6','And I saw the woman drunken with the blood of the saints, and with the blood of the martyrs of Jesus: and when I saw her, I wondered with great admiration.'),
(359,'Revelation 18:5','For her sins have reached unto heaven, and God hath remembered her iniquities.'),
(360,'Zechariah 4:4','So I answered and spake to the angel that talked with me, saying, What [are] these, my lord?'),
(361,'Revelation 19:4','And the four and twenty elders and the four beasts fell down and worshipped God that sat on the throne, saying, Amen; Alleluia.'),
(362,'Revelation 20:9','And they went up on the breadth of the earth, and compassed the camp of the saints about, and the beloved city: and fire came down from God out of heaven, and devoured them.'),
(363,'Zechariah 12:1','The burden of the word of the LORD for Israel, saith the LORD, which stretcheth forth the heavens, and layeth the foundation of the earth, and formeth the spirit of man within him.'),
(364,'Revelation 21:2','And I John saw the holy city, new Jerusalem, coming down from God out of heaven, prepared as a bride adorned for her husband.'),
(365,'Revelation 22:1','And he shewed me a pure river of water of life, clear as crystal, proceeding out of the throne of God and of the Lamb.')
on conflict(day_number) do update set reference=excluded.reference,verse_text=excluded.verse_text;
alter table oasis_private.connect_notices drop constraint connect_notices_kind_check;
alter table oasis_private.connect_notices add constraint connect_notices_kind_check check(kind in ('account','profile','welcome','registration','programme','birthday','bbc','unit','test','sermon','manual','devotional','prophetic-prayer','daily-verse'));
create or replace function oasis_private.daily_verse_release(local_now timestamp default (clock_timestamp() at time zone 'Africa/Lagos')) returns integer
language plpgsql security definer set search_path='' as $$
declare v oasis_private.daily_verse_calendar%rowtype; n integer; d date:=local_now::date;
begin
 if local_now::time<time '05:00' or local_now::time>=time '06:00' then return 0;end if;
 select * into v from oasis_private.daily_verse_calendar where day_number=least(365,extract(doy from d)::int);
 if not found then return 0;end if;
 insert into oasis_private.connect_notices(key,user_id,kind,title,body,email_state)
 select 'daily-verse:'||d::text||':'||a.user_id,a.user_id,'daily-verse',left('Verse of the day: '||v.reference||' (KJV)',220),left(v.verse_text,450),'not_requested'
 from oasis_private.portal_accounts a join auth.users u on u.id=a.user_id and u.email_confirmed_at is not null and not coalesce(u.is_anonymous,false)
 where a.state='approved' on conflict(key) do nothing;
 get diagnostics n=row_count;return n;
end $$;
revoke all on function oasis_private.daily_verse_release(timestamp) from public,anon,authenticated;
-- Existing push preferences and approved-account protection continue to apply.
-- Preserve private-preview preferences; route even generic notifications to the daily verse.
do $patch$ declare def text; patched text; begin
 select pg_get_functiondef('oasis_private.push_worker(text,text,jsonb)'::regprocedure) into def;
 patched:=replace(def,'''birthday'',''programme'',''registration'',''sermon'',''welcome'',''devotional'',''prophetic-prayer''','''birthday'',''programme'',''registration'',''sermon'',''welcome'',''devotional'',''prophetic-prayer'',''daily-verse''');
 patched:=replace(patched,'when n.kind=''prophetic-prayer'' then ''prophecy:''||split_part(n.key,'':'',2) else ''notifications''','when n.kind=''prophetic-prayer'' then ''prophecy:''||split_part(n.key,'':'',2) when n.kind=''daily-verse'' then ''daily-verse:''||split_part(n.key,'':'',2) else ''notifications''');
 if patched=def or strpos(patched,'''daily-verse:''||split_part')=0 then raise exception 'Push dispatcher changed; review migration';end if;
 execute patched;
end $patch$;
select cron.schedule('oasis-verse-of-day','*/5 4 * * *',$cron$select oasis_private.daily_verse_release();$cron$);
notify pgrst,'reload schema';
