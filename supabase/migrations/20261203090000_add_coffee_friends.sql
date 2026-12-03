alter table public.kk_members drop constraint kk_members_id_check, add constraint kk_members_id_check check (id between 1 and 999);
CREATE OR REPLACE FUNCTION public.kk_action(a text, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare m public.kk_members%rowtype; o public.kk_orders%rowtype; t timestamptz; k text; result jsonb; mode_now text; mid integer; n integer; fresh boolean:=false; special jsonb; v_nickname text; v_second text; v_guest text; v_count integer; unavailable text[]; allowed_drinks constant text[]:=array['Espresso','Long Black','Americano','Cortado','Cappuccino','Latte','Mocha','Kakao','Dagens spesial'];
begin
 if a in ('watch_start','native_watch_state','native_watch_stop') then return public.kk_watch(case when a='watch_start' then 'start' else a end,p); end if;
 perform pg_catalog.pg_advisory_xact_lock(790221);
 with expired as (update public.kk_orders set status='expired',updated_at=now() where (status in ('pending','proposed') and pickup <= now()) or (status='accepted' and pickup < now()-interval '2 hours') returning member_id,case when second_drink is null then 1 else 2 end as units)
 update public.kk_members x set credits=least(3,x.credits+e.units) from expired e where x.id=e.member_id;
 update public.kk_orders set status='no_show',updated_at=now() where status in ('preparing','ready') and pickup < now()-interval '2 hours';
 delete from public.kk_orders where status in ('collected','rejected','cancelled','expired','no_show') and updated_at < now()-interval '24 hours';
 select mode,menu_unavailable into mode_now,unavailable from public.kk_settings where id=1;
 special=jsonb_build_object('title','Dagens spesial','detail','','revision',0);
 if a='admin_menu' then
  if not coalesce((p->>'drink')=any(allowed_drinks),false) or jsonb_typeof(p->'available') is distinct from 'boolean' then raise exception 'Ugyldig menyval'; end if;
  update public.kk_settings set menu_unavailable=case when (p->>'available')::boolean then array_remove(menu_unavailable,p->>'drink') when (p->>'drink')=any(menu_unavailable) then menu_unavailable else array_append(menu_unavailable,p->>'drink') end where id=1;
  return jsonb_build_object('ok',true);
 elsif a='admin_state' then
  return jsonb_build_object('mode',mode_now,'unavailable',to_jsonb(unavailable),'special',special,'card_revision',(select encode(extensions.digest(coalesce(string_agg(id::text||':'||coalesce(qr_hash,'')||':'||active::text,',' order by id),''),'sha256'),'hex') from public.kk_members where id<=8),'members',(select jsonb_agg(jsonb_build_object('id',id,'name',name,'active',active,'credits',credits,'linked',browser_hash is not null,'pending',pending_hash is not null and pending_until>now(),'activation_code',case when pending_until>now() then substr(pending_hash,1,6) end) order by id) from public.kk_members),'orders',coalesce((select jsonb_agg(to_jsonb(q) order by q.pickup) from (select x.id,x.member_id,coalesce(x.nickname,mb.name) as name,x.nickname,x.drink,x.second_drink,x.second_nickname,x.special_title,x.special_detail,x.pickup,x.status from public.kk_orders x join public.kk_members mb on mb.id=x.member_id where x.status in ('pending','proposed','accepted','preparing','ready')) q),'[]'::jsonb));
 elsif a='admin_special' then
  raise exception 'Dagens spesial er eit fast menyval og treng inga innstilling.';
 elsif a='admin_mode' then
  update public.kk_settings set mode=p->>'mode' where id=1; return jsonb_build_object('ok',true);
 elsif a='admin_push' then
  insert into public.kk_push(endpoint,subscription) values(p->'subscription'->>'endpoint',p->'subscription') on conflict(endpoint) do update set subscription=excluded.subscription; return jsonb_build_object('ok',true);
 elsif a='admin_add_friend' then
  v_nickname=btrim(coalesce(p->>'name',''));
  if char_length(v_nickname)<1 or char_length(v_nickname)>30 or v_nickname ~ '[[:cntrl:]]' then raise exception 'Skriv namn på 1–30 teikn'; end if;
  if not coalesce((p->>'qr_hash') ~ '^[a-f0-9]{64}$',false) then raise exception 'Ugyldig kortnøkkel'; end if;
  select * into m from public.kk_members where qr_hash=p->>'qr_hash';
  if found then
   if m.id<=8 or not m.active or m.name is distinct from v_nickname then raise exception 'Kortnøkkelen er allereie i bruk'; end if;
   return jsonb_build_object('ok',true,'id',m.id,'name',m.name);
  end if;
  select greatest(8,coalesce(max(id),8))+1 into mid from public.kk_members;
  if mid>999 then raise exception 'Medlemsgrensa er nådd'; end if;
  insert into public.kk_members(id,name,active,credits,qr_hash) values(mid,v_nickname,true,3,p->>'qr_hash');
  return jsonb_build_object('ok',true,'id',mid,'name',v_nickname);
 elsif a='admin_rename' then
  mid=(p->>'id')::integer;
  if length(trim(coalesce(p->>'name','')))>40 then raise exception 'Maks 40 teikn'; end if;
  update public.kk_members set name=coalesce(nullif(trim(p->>'name'),''),'KK-'||lpad(mid::text,3,'0')) where id=mid and active;
  if not found then raise exception 'Kortet er ikkje aktivt'; end if;
  return jsonb_build_object('ok',true);
 elsif a in ('admin_issue','admin_approve','admin_renew','admin_block','admin_delete','admin_reset_browser') then
  mid=(p->>'id')::integer; select * into m from public.kk_members where id=mid for update;
  if not found then raise exception 'Ukjent medlem'; end if;
  if a='admin_delete' then
   if p->>'confirm' is distinct from ('KK-'||lpad(mid::text,3,'0')) then raise exception 'Stadfest rett medlemsnummer'; end if;
   delete from public.kk_orders where member_id=mid;
   update public.kk_members set name='',active=false,credits=3,qr_hash=null,browser_hash=null,pending_hash=null,pending_until=null where id=mid;
  elsif a='admin_reset_browser' then
   if not m.active or m.qr_hash is null then raise exception 'Kortet er ikkje aktivt'; end if;
   update public.kk_members set browser_hash=null,pending_hash=null,pending_until=null where id=mid;
  elsif a='admin_issue' then
   if exists(select 1 from public.kk_orders where member_id=mid and status in ('pending','proposed','accepted','preparing','ready')) then raise exception 'Avslutt aktiv bestilling først'; end if;
   if length(trim(coalesce(p->>'name','')))>40 then raise exception 'Maks 40 teikn'; end if;
   update public.kk_members set name=coalesce(nullif(trim(p->>'name'),''),'KK-'||lpad(mid::text,3,'0')),active=true,credits=case when qr_hash is null then 3 else credits end,qr_hash=p->>'qr_hash',browser_hash=null,pending_hash=null,pending_until=null where id=mid;
  elsif a='admin_approve' then
   if not m.active or m.pending_hash is null or m.pending_until<=now() or coalesce(p->>'code','')<>substr(m.pending_hash,1,6) then raise exception 'Ingen gyldig aktivering'; end if;
   update public.kk_members set browser_hash=pending_hash,pending_hash=null,pending_until=null where id=mid;
  elsif a='admin_renew' then
   if not m.active or m.credits<>0 or exists(select 1 from public.kk_orders where member_id=mid and status in ('pending','proposed','accepted','preparing','ready')) then raise exception 'Fornying krev null klipp og inga aktiv bestilling'; end if;
   update public.kk_members set credits=3 where id=mid;
  else
   update public.kk_members set active=false,browser_hash=null,pending_hash=null,pending_until=null where id=mid;
   with cancelled as (update public.kk_orders set status='cancelled',updated_at=now() where member_id=mid and status in ('pending','proposed','accepted') returning second_drink) select coalesce(sum(case when second_drink is null then 1 else 2 end),0) into n from cancelled;
   update public.kk_members set credits=least(3,credits+n) where id=mid;
   update public.kk_orders set status='no_show',updated_at=now() where member_id=mid and status in ('preparing','ready');
  end if;
  return jsonb_build_object('ok',true);
 elsif a='admin_order' then
  select member_id into mid from public.kk_orders where id=(p->>'id')::uuid;
  perform 1 from public.kk_members where id=mid for update;
  select * into o from public.kk_orders where id=(p->>'id')::uuid for update;
  if not found then raise exception 'Ukjent bestilling'; end if;
  k=p->>'status'; t=o.pickup;
  if k='rejected' and o.status in ('pending','proposed','accepted','preparing','ready') then
   update public.kk_members set credits=least(3,credits+case when o.second_drink is null then 1 else 2 end) where id=o.member_id;
  elsif k='proposed' and o.status in ('pending','accepted','proposed') then
   t=(p->>'pickup')::timestamptz;
   if t<now() or t>now()+interval '24 hours' then raise exception 'Ugyldig hentetid'; end if;
  elsif (k='accepted' and o.status='pending') or (k='preparing' and o.status='accepted') or (k='ready' and o.status in ('accepted','preparing')) or (k='collected' and o.status='ready') or (k='no_show' and o.status in ('preparing','ready') and o.pickup<=now()) then null;
  else raise exception 'Ugyldig statusendring'; end if;
  update public.kk_orders set status=k,pickup=t,updated_at=now() where id=o.id; return jsonb_build_object('ok',true);
 end if;
 select * into m from public.kk_members where qr_hash=p->>'qr_hash' for update;
 if not found or not m.active then raise exception 'Kortet er ikkje gyldig'; end if;
 -- A valid active personal QR card is the customer credential. No browser approval.
 if a='order' then
  select * into o from public.kk_orders where member_id=m.id and request_id=(p->>'request_id')::uuid;
  if not found then
   if mode_now='closed' then raise exception 'Kaffibaren er stengd'; end if;
   if not coalesce((p->>'drink')=any(allowed_drinks),false) or (p->>'drink')=any(unavailable) then raise exception 'Drikka er ikkje tilgjengeleg no'; end if;
   v_second=nullif(btrim(p->>'second_drink'),''); v_count=case when v_second is null then 1 else 2 end;
   if v_second is not null and (not (v_second=any(allowed_drinks)) or v_second=any(unavailable)) then raise exception 'Andre drikka er ikkje tilgjengeleg no'; end if;
   if m.credits<v_count then raise exception 'Ikkje nok klipp att'; end if;
   if exists(select 1 from public.kk_orders where member_id=m.id and status in ('pending','proposed','accepted','preparing','ready')) then raise exception 'Du har allereie ei aktiv bestilling'; end if;
   t=(p->>'pickup')::timestamptz;
   if t<=now() or t>now()+interval '24 hours' or (mode_now='busy' and t<now()+interval '30 minutes') then raise exception 'Vel eit seinare hentetidspunkt'; end if;
   v_nickname=case when p ? 'nickname' then btrim(p->>'nickname') else coalesce(nullif(btrim(m.name),''),'KK-'||lpad(m.id::text,3,'0')) end;
   if v_nickname is null or char_length(v_nickname)<1 or char_length(v_nickname)>30 or v_nickname ~ '[[:cntrl:]]' then raise exception 'Skriv eit kallenamn på 1–30 teikn'; end if;
   v_guest=case when v_second is not null then coalesce(nullif(btrim(p->>'second_nickname'),''),v_nickname) end;
   if v_guest is not null and (char_length(v_guest)>30 or v_guest ~ '[[:cntrl:]]') then raise exception 'Ugyldig namn på mottakar'; end if;
   insert into public.kk_orders(member_id,drink,pickup,request_id,nickname,second_drink,second_nickname) values(m.id,p->>'drink',t,(p->>'request_id')::uuid,v_nickname,v_second,v_guest) returning * into o;
   update public.kk_members set credits=credits-v_count where id=m.id returning * into m;
   fresh=true;
  end if;
 elsif a in ('accept','cancel') then
  select * into o from public.kk_orders where member_id=m.id and id=(p->>'id')::uuid for update;
  if not found then raise exception 'Ukjend bestilling'; end if;
  if a='accept' and o.status='proposed' then update public.kk_orders set status='accepted',updated_at=now() where id=o.id;
  elsif a='cancel' and o.status in ('pending','proposed','accepted') then
   update public.kk_orders set status='cancelled',updated_at=now() where id=o.id;
   update public.kk_members set credits=least(3,credits+case when o.second_drink is null then 1 else 2 end) where id=m.id returning * into m;
  else raise exception 'Bestillinga kan ikkje endrast'; end if;
 elsif a not in ('state','activate') then raise exception 'Ukjend handling'; end if;
 select coalesce((select jsonb_build_object('id',id,'nickname',nickname,'drink',drink,'second_drink',second_drink,'second_nickname',second_nickname,'special_title',special_title,'special_detail',special_detail,'pickup',pickup,'status',status) from public.kk_orders where member_id=m.id order by (status in ('pending','proposed','accepted','preparing','ready')) desc,created_at desc,updated_at desc,id desc limit 1),'null'::jsonb) into result;
 return jsonb_build_object('activation','approved','name',m.name,'credits',m.credits,'mode',mode_now,'unavailable',to_jsonb(unavailable),'special',special,'order',result,'notify',fresh,'max_drinks',2);
end $function$
;
