-- 나의 앱 서랍 v1.03 | 기존 개인용 서랍을 여러 서랍으로 확장
-- 기존 v1.00 SQL을 실행한 프로젝트의 SQL Editor에서 전체 실행하세요.
-- 관리자 계정, 기존 id=1의 제목·배치·버전 및 다른 앱 테이블은 그대로 유지합니다.
-- 같은 프로젝트에서 다시 실행해도 기존 서랍을 초기화하지 않습니다.
-- 서랍 목록은 공개이며 등록된 공통 관리자만 추가/수정할 수 있습니다.

begin;

do $$
begin
  if to_regclass('public.app_drawer_v1') is null or to_regclass('public.drawer_admin_v1') is null then
    raise exception '기존 앱 서랍의 두 테이블이 없습니다. 개인용 앱 서랍에서 쓰는 Supabase 프로젝트를 선택하세요.';
  end if;
  if not exists (select 1 from public.drawer_admin_v1 where id is true) then
    raise exception '등록된 앱 서랍 관리자가 없습니다. 기존 앱 서랍의 관리자 등록을 먼저 확인하세요.';
  end if;
end $$;

lock table public.app_drawer_v1 in access exclusive mode;
alter table public.app_drawer_v1 add column if not exists drawer_id text;

-- 기존 1번 행을 개인용으로 사용합니다. JSON 데이터는 변경하지 않습니다.
update public.app_drawer_v1 set drawer_id='personal'
 where id=1 and drawer_id is null;

do $$
begin
  if not exists (select 1 from public.app_drawer_v1 where id=1 and drawer_id='personal') then
    raise exception '기존 개인용 서랍 1번을 찾지 못했습니다. 데이터를 확인하세요.';
  end if;
end $$;

alter table public.app_drawer_v1 alter column drawer_id set not null;
create unique index if not exists app_drawer_v1_drawer_id_key on public.app_drawer_v1(drawer_id);

-- v1.00에서 사용했던 1번 전용 제약만 교체합니다.
alter table public.app_drawer_v1 drop constraint if exists app_drawer_v1_id_check;
do $$
begin
  if not exists (select 1 from pg_constraint where conrelid='public.app_drawer_v1'::regclass and conname='drawer_identity_v103') then
    alter table public.app_drawer_v1 add constraint drawer_identity_v103
    check (drawer_id ~ '^[a-z][a-z0-9_-]{0,47}$' and
           ((id=1 and drawer_id='personal') or (id>1 and drawer_id<>'personal')));
  end if;
  if exists (select 1 from pg_attribute where attrelid='public.app_drawer_v1'::regclass
             and attname='id' and attidentity='' and not attisdropped) then
    alter table public.app_drawer_v1 alter column id add generated always as identity (start with 2);
  end if;
end $$;

-- 공개 열람, 기존 공통 관리자만 작성. 로그인만으로는 편집할 수 없습니다.
alter table public.drawer_admin_v1 enable row level security;
revoke all on public.drawer_admin_v1 from public,anon,authenticated;
grant select on public.drawer_admin_v1 to authenticated;
drop policy if exists own_admin on public.drawer_admin_v1;
create policy own_admin on public.drawer_admin_v1 for select to authenticated
  using (uid = (select auth.uid()));

alter table public.app_drawer_v1 enable row level security;
revoke all on public.app_drawer_v1 from public,anon,authenticated;
grant select on public.app_drawer_v1 to anon,authenticated;
grant insert(drawer_id,layout,revision) on public.app_drawer_v1 to authenticated;
grant update(layout,revision) on public.app_drawer_v1 to authenticated;

drop policy if exists drawer_read on public.app_drawer_v1;
create policy drawer_read on public.app_drawer_v1 for select to anon,authenticated using (true);

drop policy if exists drawer_create_v103 on public.app_drawer_v1;
create policy drawer_create_v103 on public.app_drawer_v1 for insert to authenticated
  with check (drawer_id <> 'personal' and revision=1
     and exists(select 1 from public.drawer_admin_v1 where uid=(select auth.uid())));

drop policy if exists drawer_write on public.app_drawer_v1;
create policy drawer_write on public.app_drawer_v1 for update to authenticated
  using (exists(select 1 from public.drawer_admin_v1 where uid=(select auth.uid())))
  with check (exists(select 1 from public.drawer_admin_v1 where uid=(select auth.uid())));

notify pgrst,'reload schema';
commit;

-- 결과에 personal / 1이 표시되는지 확인하세요.
select drawer_id, id, revision, layout->>'title' as title,
       jsonb_array_length(layout->'apps') as occupied_slots
from public.app_drawer_v1 order by id;
