begin;

create table classroom_private.board_meetings (
  meeting_date date primary key,
  report_html text not null,
  voting_open boolean not null default true
);
create table classroom_private.board_responses (
  meeting_date date not null references classroom_private.board_meetings,
  user_id uuid not null references auth.users on delete cascade,
  opinion text not null default '' check (char_length(opinion) <= 4000),
  vote_staff text check (vote_staff in ('yes','no','defer')),
  vote_transition text check (vote_transition in ('yes','no','defer')),
  updated_at timestamptz not null default now(),
  primary key (meeting_date,user_id)
);
alter table classroom_private.board_meetings enable row level security;
alter table classroom_private.board_responses enable row level security;
revoke all on classroom_private.board_meetings, classroom_private.board_responses from public,anon,authenticated;

create function classroom_private.can_vote_board() returns boolean
language sql stable security definer set search_path='' as $$
  select auth.uid() is not null and classroom_private.active() and exists (
    select 1 from classroom_private.directors d join auth.users u on lower(u.email)=d.email
    where u.id=auth.uid() and d.enabled and d.role='director'
  )
$$;

create function classroom_private.board_material(p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null or not classroom_private.can_view_reports() then
    raise exception 'board access required' using errcode='42501';
  end if;
  return (
    select jsonb_build_object('report_html',m.report_html,
      'can_vote',m.voting_open and classroom_private.can_vote_board(),
      'my_response',case when classroom_private.can_vote_board() then
        (select jsonb_build_object('opinion',r.opinion,'vote_staff',r.vote_staff,
          'vote_transition',r.vote_transition,'updated_at',r.updated_at)
         from classroom_private.board_responses r where r.meeting_date=m.meeting_date and r.user_id=auth.uid())
      end)
    from classroom_private.board_meetings m where m.meeting_date=p_date
  );
end $$;

create function classroom_private.board_submit(p_date date,p_opinion text,p_staff text,p_transition text) returns void
language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or not classroom_private.can_vote_board() then
    raise exception 'director access required' using errcode='42501';
  end if;
  perform 1 from classroom_private.board_meetings where meeting_date=p_date and voting_open for share;
  if not found then raise exception 'voting is closed' using errcode='42501'; end if;
  if nullif(btrim(p_opinion),'') is null and p_staff is null and p_transition is null then
    raise exception 'opinion or vote required' using errcode='22023';
  end if;
  insert into classroom_private.board_responses(meeting_date,user_id,opinion,vote_staff,vote_transition)
  values(p_date,auth.uid(),coalesce(btrim(p_opinion),''),p_staff,p_transition)
  on conflict(meeting_date,user_id) do update set opinion=excluded.opinion,
    vote_staff=excluded.vote_staff,vote_transition=excluded.vote_transition,updated_at=now();
end $$;

create function classroom_private.board_results(p_date date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if auth.uid() is null or not classroom_private.is_admin() then
    raise exception 'admin access required' using errcode='42501';
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object('name',p.name,'opinion',r.opinion,
      'vote_staff',r.vote_staff,'vote_transition',r.vote_transition,'updated_at',r.updated_at)
      order by r.updated_at desc),'[]'::jsonb)
    from classroom_private.board_responses r
    join classroom_private.profiles p on p.id=r.user_id where r.meeting_date=p_date
  );
end $$;

revoke all on function classroom_private.can_vote_board(),classroom_private.board_material(date),
  classroom_private.board_submit(date,text,text,text),classroom_private.board_results(date) from public,anon,authenticated;
grant execute on function classroom_private.board_material(date),classroom_private.board_submit(date,text,text,text),
  classroom_private.board_results(date) to authenticated;

create function public.somnium_board_material(p_date date) returns jsonb
language sql stable security invoker set search_path='' as $$select classroom_private.board_material(p_date)$$;
create function public.somnium_board_submit(p_date date,p_opinion text,p_staff text,p_transition text) returns void
language sql security invoker set search_path='' as $$select classroom_private.board_submit(p_date,p_opinion,p_staff,p_transition)$$;
create function public.somnium_board_results(p_date date) returns jsonb
language sql stable security invoker set search_path='' as $$select classroom_private.board_results(p_date)$$;
revoke all on function public.somnium_board_material(date),public.somnium_board_submit(date,text,text,text),
  public.somnium_board_results(date) from public,anon,authenticated;
grant execute on function public.somnium_board_material(date),public.somnium_board_submit(date,text,text,text),
  public.somnium_board_results(date) to authenticated;
commit;
