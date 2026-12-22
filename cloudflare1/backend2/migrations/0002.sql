-- Only convert the original disposable demo registrations with generated placeholder URLs.
UPDATE sites SET config=json_set(config,'$.direct',json('true'),'$.callbacks',json('[]')), rev=rev+1
WHERE id IN ('sign-in','private-notes','shared-list','images','speech','transcribe')
AND json_array_length(config,'$.callbacks')=1
AND json_extract(config,'$.callbacks[0]')='https://backend2-'||id||'.arfanc.workers.dev/';
