-- Portal Vanguarda: histórico das simulações (simuladores novos, como a Estimativa da produção).
-- Rode no Supabase: SQL Editor > New query > colar > Run. Pode rodar de novo; não apaga nada.
--
-- Uma tabela só, com dois usos:
--   * quem está logado: a simulação fica no histórico da própria conta (user_id = a conta);
--   * visitante sem conta: a simulação vai para a base geral do portal (user_id vazio), sem nenhum dado pessoal.
-- O site só grava. Cada pessoa logada lê apenas o próprio histórico; a base geral ninguém lê pelo site
-- (só o administrador, pelo painel do Supabase). Ao excluir a conta, o histórico dela vai junto (on delete cascade).

create table if not exists public.simulacoes (
  id          bigint generated always as identity primary key,
  user_id     uuid references auth.users (id) on delete cascade,
  simulador   text not null check (simulador ~ '^[a-z0-9-]{1,30}$'),
  nome        text check (char_length(nome) <= 60),
  entradas    jsonb not null check (jsonb_typeof(entradas) = 'object' and pg_column_size(entradas) <= 2000),
  resultados  jsonb not null check (jsonb_typeof(resultados) = 'object' and pg_column_size(resultados) <= 4000),
  criado_em   timestamptz not null default now()
);
create index if not exists simulacoes_user_idx on public.simulacoes (user_id, criado_em desc) where user_id is not null;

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

revoke all on public.simulacoes from anon, authenticated;
grant insert on public.simulacoes to anon;
grant select, insert on public.simulacoes to authenticated;
grant all on public.simulacoes to service_role;
