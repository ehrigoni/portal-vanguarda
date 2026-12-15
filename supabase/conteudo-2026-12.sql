-- Portal Vanguarda: trilhas de conteúdo (aba Conteúdo do Administrador)
-- Rode no Supabase DEPOIS do schema.sql e do admin.sql: SQL Editor > New query > colar > Run.
-- Pode rodar de novo; não apaga nada.
--
-- Uma trilha tem passos em ordem. Cada passo traz um texto explicativo e, se quiser, o link de um vídeo
-- (YouTube ou Vimeo; o vídeo não fica hospedado no portal).
-- Quem lê:
--   - administrador: tudo, inclusive rascunhos;
--   - quem tem conta: trilhas publicadas e todos os passos delas;
--   - visitante sem conta: só os passos marcados como amostra pública, de trilhas publicadas.
-- Quem grava: só o administrador, pelas funções admin_salvar_trilha e admin_excluir_trilha
-- (o site não tem permissão de escrita nas tabelas).
-- O campo "acesso" (gratis ou plano) já existe para os planos futuros; por enquanto todo cadastrado lê tudo.

create table if not exists public.trilhas (
  id            uuid primary key default gen_random_uuid(),
  titulo        text not null check (char_length(titulo) between 1 and 120),
  resumo        text not null default '' check (char_length(resumo) <= 600),
  ordem         integer not null default 0,
  publicada     boolean not null default false,
  acesso        text not null default 'gratis' check (acesso in ('gratis', 'plano')),
  criado_em     timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);

create table if not exists public.trilha_passos (
  id              uuid primary key default gen_random_uuid(),
  trilha_id       uuid not null references public.trilhas (id) on delete cascade,
  ordem           integer not null default 0,
  titulo          text not null check (char_length(titulo) between 1 and 120),
  texto           text not null default '' check (char_length(texto) <= 20000),
  video_url       text check (video_url is null or video_url ~ '^https://(www\.|m\.|player\.)?(youtube\.com|youtu\.be|vimeo\.com)/'),
  amostra_publica boolean not null default false
);
create index if not exists trilha_passos_trilha_idx on public.trilha_passos (trilha_id, ordem);

alter table public.trilhas enable row level security;
alter table public.trilha_passos enable row level security;

-- As políticas de uma tabela consultam a outra por funções security definer, para não entrar em recursão no RLS.
create or replace function public._trilha_publicada(p_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.trilhas t where t.id = p_id and t.publicada);
$$;
create or replace function public._trilha_tem_amostra(p_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.trilha_passos p where p.trilha_id = p_id and p.amostra_publica);
$$;
revoke all on function public._trilha_publicada(uuid) from public;
revoke all on function public._trilha_tem_amostra(uuid) from public;
grant execute on function public._trilha_publicada(uuid) to anon, authenticated;
grant execute on function public._trilha_tem_amostra(uuid) to anon, authenticated;

drop policy if exists "conta le trilhas publicadas" on public.trilhas;
create policy "conta le trilhas publicadas" on public.trilhas
  for select to authenticated using (publicada or public.is_admin());

drop policy if exists "visitante le trilhas com amostra" on public.trilhas;
create policy "visitante le trilhas com amostra" on public.trilhas
  for select to anon using (publicada and public._trilha_tem_amostra(id));

drop policy if exists "conta le passos de trilhas publicadas" on public.trilha_passos;
create policy "conta le passos de trilhas publicadas" on public.trilha_passos
  for select to authenticated using (public.is_admin() or public._trilha_publicada(trilha_id));

drop policy if exists "visitante le passos de amostra" on public.trilha_passos;
create policy "visitante le passos de amostra" on public.trilha_passos
  for select to anon using (amostra_publica and public._trilha_publicada(trilha_id));

revoke all on public.trilhas from anon, authenticated;
revoke all on public.trilha_passos from anon, authenticated;
grant select on public.trilhas to anon, authenticated;
grant select on public.trilha_passos to anon, authenticated;

-- Salva uma trilha e todos os passos dela de uma vez (os passos que não vierem na lista são apagados).
-- p_trilha: {id?, titulo, resumo, ordem, publicada, acesso}
-- p_passos: [{titulo, texto, video_url, amostra_publica}, ...] na ordem em que aparecem.
create or replace function public.admin_salvar_trilha(p_trilha jsonb, p_passos jsonb)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
  v_passo jsonb;
  v_i integer := 0;
  v_video text;
begin
  perform public._exigir_admin();
  if jsonb_typeof(p_trilha) <> 'object' or jsonb_typeof(p_passos) <> 'array' then
    raise exception 'dados inválidos';
  end if;
  if jsonb_array_length(p_passos) > 100 then raise exception 'no máximo 100 passos por trilha'; end if;

  v_id := nullif(p_trilha->>'id', '')::uuid;
  if v_id is null then
    insert into public.trilhas (titulo, resumo, ordem, publicada, acesso)
    values (btrim(p_trilha->>'titulo'), coalesce(p_trilha->>'resumo', ''), coalesce((p_trilha->>'ordem')::integer, 0),
            coalesce((p_trilha->>'publicada')::boolean, false), coalesce(p_trilha->>'acesso', 'gratis'))
    returning id into v_id;
  else
    update public.trilhas set
      titulo = btrim(p_trilha->>'titulo'),
      resumo = coalesce(p_trilha->>'resumo', ''),
      ordem = coalesce((p_trilha->>'ordem')::integer, 0),
      publicada = coalesce((p_trilha->>'publicada')::boolean, false),
      acesso = coalesce(p_trilha->>'acesso', 'gratis'),
      atualizado_em = now()
    where id = v_id;
    if not found then raise exception 'trilha não encontrada'; end if;
  end if;

  delete from public.trilha_passos where trilha_id = v_id;
  for v_passo in select * from jsonb_array_elements(p_passos) loop
    v_i := v_i + 1;
    v_video := nullif(btrim(coalesce(v_passo->>'video_url', '')), '');
    insert into public.trilha_passos (trilha_id, ordem, titulo, texto, video_url, amostra_publica)
    values (v_id, v_i, btrim(v_passo->>'titulo'), coalesce(v_passo->>'texto', ''), v_video,
            coalesce((v_passo->>'amostra_publica')::boolean, false));
  end loop;
  return v_id;
end;
$$;

create or replace function public.admin_excluir_trilha(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public._exigir_admin();
  delete from public.trilhas where id = p_id;
end;
$$;

revoke all on function public.admin_salvar_trilha(jsonb, jsonb) from public, anon;
grant execute on function public.admin_salvar_trilha(jsonb, jsonb) to authenticated;
revoke all on function public.admin_excluir_trilha(uuid) from public, anon;
grant execute on function public.admin_excluir_trilha(uuid) to authenticated;
