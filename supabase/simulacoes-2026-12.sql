-- Portal Vanguarda: histórico das simulações (simuladores novos, como a Estimativa da produção).
-- Rode no Supabase: SQL Editor > New query > colar > Run. Pode rodar de novo; só apaga simulações sem conta gravadas pela versão anterior.
--
-- A simulação só é gravada quando a pessoa logada clica em "Salvar simulação". Sem conta, o site mostra
-- "Cadastre-se para salvar" e nada é gravado. Cada simulação fica no histórico da própria conta (user_id):
-- só a própria pessoa lê e exclui (o × no site apaga só aquela simulação). Ao excluir a conta, o histórico vai junto.
-- Cada registro guarda: id, conta, simulador, nome, entradas e resultados com todas as casas, fórmulas usadas
-- e data e hora (criado_em).
--
-- Quem já rodou a versão anterior: este arquivo tira a gravação sem conta (base geral) e o gatilho de prazo dela.

create table if not exists public.simulacoes (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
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

alter table public.simulacoes enable row level security;

drop policy if exists "logado grava no proprio historico" on public.simulacoes;
create policy "logado grava no proprio historico" on public.simulacoes
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "visitante grava na base geral" on public.simulacoes;

drop policy if exists "logado le o proprio historico" on public.simulacoes;
create policy "logado le o proprio historico" on public.simulacoes
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "logado exclui do proprio historico" on public.simulacoes;
create policy "logado exclui do proprio historico" on public.simulacoes
  for delete to authenticated using (user_id = auth.uid());

revoke all on public.simulacoes from anon, authenticated;
grant select, insert, delete on public.simulacoes to authenticated;
grant all on public.simulacoes to service_role;

-- Sem base geral: apaga o que tenha sido gravado sem conta pela versão anterior e tira o gatilho de prazo.
delete from public.simulacoes where user_id is null;
alter table public.simulacoes alter column user_id set not null;
drop trigger if exists simulacoes_prazo on public.simulacoes;
drop function if exists public._simulacoes_prazo();
drop index if exists public.simulacoes_geral_idx;
