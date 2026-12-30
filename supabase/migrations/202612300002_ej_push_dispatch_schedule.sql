select cron.schedule('ej-push-dispatch','* * * * *',$job$
 select net.http_post(url:='https://ntualkoalqsnumewzkmx.supabase.co/functions/v1/ej-push',headers:=jsonb_build_object('Content-Type','application/json','x-ej-dispatch',(select dispatch_token from public.ej_push_config where id=1)),body:='{"action":"dispatch"}'::jsonb,timeout_milliseconds:=20000)
 where exists(select 1 from public.ej_push_queue where status='pending' and next_attempt<=now() and attempts<5);
$job$);