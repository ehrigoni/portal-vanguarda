-- Portal Vanguarda: dois papéis para o vanguardista que apoia
-- Rode no Supabase DEPOIS do painel.sql: SQL Editor > New query > colar > Run. Pode rodar de novo; não apaga nada.
--
-- O vanguardista que fez pelo menos 1 apoio pago e não estornado continua vanguardista (simuladores, Meu negócio)
-- e passa a ter também o que o apoiador tem: perfil de apoiador (selos e material), grupos e o próprio impacto.
-- O apoio conta pela mesma regra do painel: mesmo CPF/CNPJ e mesmo celular ou e-mail da conta.
-- Todo vanguardista pode chamar impacto_apoiador, para ver a vitrine de selos com cadeado; sem apoio, os
-- números vêm zerados e nenhum selo é liberado (a regra dos selos continua em _selos_liberados e validar_selos).

-- 1. A conta apoia? Apoiador sempre; vanguardista quando tem pelo menos 1 apoio pago e não estornado.
create or replace function public._apoia(p_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.perfis p
    where p.id = p_id
      and (p.tipo = 'apoiador'
        or (p.tipo = 'vanguardista' and p.doc is not null and exists (
              select 1 from public.apoios a
              where a.doc = p.doc and a.estornado_em is null
                and (a.fone = p.fone or (nullif(a.email, '') is not null and a.email = lower(trim(coalesce(p.email, ''))))))))
  );
$$;
revoke all on function public._apoia(uuid) from public, anon;
grant execute on function public._apoia(uuid) to authenticated;

-- 2. Perfil de apoiador (marca, selos escolhidos): quem apoia, de qualquer tipo de conta.
drop policy if exists "apoiador cria o proprio perfil" on public.apoiador_perfil;
create policy "apoiador cria o proprio perfil" on public.apoiador_perfil
  for insert with check (auth.uid() = id and public._apoia(auth.uid()));

-- 3. Grupos de vanguardistas: quem apoia, de qualquer tipo de conta (no máximo 20 por conta, como antes).
drop policy if exists "apoiador cria grupos" on public.grupos;
create policy "apoiador cria grupos" on public.grupos
  for insert with check (
    apoiador_id = auth.uid()
    and public._apoia(auth.uid())
    and (select count(*) from public.grupos g where g.apoiador_id = auth.uid()) < 20
  );

create or replace function public.contar_grupo(p_uf text, p_cidade text, p_tipo_doc text)
returns integer
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  MIN_GRUPO constant integer := 5;
begin
  if not public._apoia(auth.uid()) then
    raise exception 'apenas apoiadores';
  end if;
  return public._grupo_seguro(p_uf, p_cidade, p_tipo_doc, MIN_GRUPO);
end;
$$;

-- 4. Impacto: apoiadores e vanguardistas. O perfil de apoiador (com o código do selo) só é criado para quem apoia.
create or replace function public.impacto_apoiador(p_ambiente text default 'producao')
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  me public.perfis;
  cod text;
  r jsonb;
begin
  select * into me from public.perfis where id = auth.uid() and tipo in ('apoiador', 'vanguardista');
  if not found then raise exception 'apenas apoiadores'; end if;
  if p_ambiente not in ('sandbox', 'producao') then raise exception 'ambiente inválido'; end if;

  if public._apoia(me.id) then
    insert into public.apoiador_perfil (id) values (me.id) on conflict (id) do nothing;
  end if;
  select codigo into cod from public.apoiador_perfil where id = me.id;

  r := public._impacto_dos_apoios(me.doc, me.fone, me.email, p_ambiente);
  return r || jsonb_build_object(
    'codigo', cod,
    'visitas_selo', coalesce((select sum(visitas) from public.selo_visitas where codigo = cod), 0),
    'cadastros_selo', (select count(*) from public.perfis where indicado_por = cod)
  );
end;
$$;

revoke all on function public.contar_grupo(text, text, text) from public, anon;
grant execute on function public.contar_grupo(text, text, text) to authenticated;
revoke all on function public.impacto_apoiador(text) from public, anon;
grant execute on function public.impacto_apoiador(text) to authenticated;
