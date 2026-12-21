-- Round 61: skills added from the WorldSkills list (flow «skset») — the list itself (codes and names only) is readable by every role,
-- so a competitor or additional expert of an added skill sees its name. Removal reasons are kept in the audit log, not in this list.
alter policy docs_public_read on public.docs using ((col = 'flow') and (id = any (array['reg', 'events', 'skset'])));
