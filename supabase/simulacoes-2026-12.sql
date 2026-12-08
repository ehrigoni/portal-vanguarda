-- Portal Vanguarda: histórico das simulações (simuladores novos, como a Estimativa da produção).
-- Rode no Supabase: SQL Editor > New query > colar > Run. Pode rodar de novo; não apaga nada que esteja no prazo.
--
-- A simulação só é gravada quando a pessoa clica em "Salvar simulação". Uma tabela só, com dois usos:
--   * quem está logado: fica no histórico da própria conta (user_id = a conta). Só a própria pessoa lê e exclui
--     (botão × no site). Ao excluir a conta, o histórico vai junto (on delete cascade).
--   * visitante sem conta: vai para a base geral do portal (user_id vazio), anônima, sem nenhum dado pessoal.
--     Ninguém lê pelo site (só o administrador, pelo painel do Supabase) e o próprio banco apaga após 24 meses.
-- Cada registro guarda: id, conta (ou vazio), simulador, nome, entradas e resultados com todas as casas,
-- fórmulas usadas e data e hora (criado_em).

create table if not exists public.simulacoes (
  id          bigint generated always as identity primary key,
  user_id     uuid references auth.users (id) on delete cascade,
  simulador   text not null check (simulador ~ '^[a-z0-9-]{1,30}$'),
  nome        text check (char_length(nome) <= 60),
  entradas    jsonb not null check (jsonb_typeof(entradas) = 'object' and pg_column_size(entradas) <= 2000),
  resultados  jsonb not null check (jsonb_typeof(resultados) = 'object' and pg_column_size(resultados) <= 4000),
  formulas    jsonb check (formulas is null or (jsonb_typeof(formulas) = 'array' and pg_column_size(formulas) <= 8000)),
  criado_em   timestamptz not null default now()
);
alter table public.simulacoes add column if not exists formulas jsonb
  check (formulas is null or (jsonb_typeof(formulas) = 'array' and pg_column_size(formulas) <= 8000));
create index if not exists simulacoes_user_idx on public.simulacoes (user_id, simulador, criado_em desc) where user_id is not null;
create index if not exists simulacoes_geral_idx on public.simulacoes (criado_em) where user_id is null;

alter table public.simulacoes enable row level security;

drop policy if exists "logado grava no proprio historico" on public.simulacoes;
create policy "logado grava no proprio historico" on public.simulacoes
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "visitante grava na base geral" on public.simulacoes;
create policy "visitante grava na base geral" on public.simulacoes
  for insert to anon with check (user_id is null);

drop policy if exists "logado le o proprio historico" on public.simulacoes;
create policy "logado le o proprio historico" on public.simulacoes
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "logado exclui do proprio historico" on public.simulacoes;
create policy "logado exclui do proprio historico" on public.simulacoes
  for delete to authenticated using (user_id = auth.uid());

revoke all on public.simulacoes from anon, authenticated;
grant insert on public.simulacoes to anon;
grant select, insert, delete on public.simulacoes to authenticated;
grant all on public.simulacoes to service_role;

-- Prazo da base geral (LGPD, retenção mínima): a cada simulação gravada, o banco apaga as anônimas com mais de 24 meses.
create or replace function public._simulacoes_prazo()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.simulacoes where user_id is null and criado_em < now() - interval '24 months';
  return null;
end;
$$;
revoke all on function public._simulacoes_prazo() from public, anon, authenticated;
drop trigger if exists simulacoes_prazo on public.simulacoes;
create trigger simulacoes_prazo after insert on public.simulacoes
  for each statement execute function public._simulacoes_prazo();
