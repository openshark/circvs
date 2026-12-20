# Restoring the database

The live database is `circvs-db`, one unmanaged Fly Postgres machine with a 1 GB volume. Fly takes a snapshot of the volume every day and keeps five days of them, so a restore can lose up to a day of races. Fly's support doesn't cover unmanaged Postgres.

Rehearsed on 2026-12-17 from a snapshot 24 hours old. The copy was up in 41 seconds, and finding, checking and removing it took about five minutes in all. Every player, login, race and result from before the snapshot matched the live database.

The emergency steps were rehearsed on 2026-12-20, on a private app running the live release (0.1.9) and two copies from one snapshot. The copies took 61 and 42 seconds to make. Moving the app to the second copy took 21 seconds, and the site was down for about 5 of them. Going back by attaching the first database again failed, so the steps below save its address first.

A restore never touches `circvs-db`: it makes a second Postgres app from a snapshot.

## Make a copy from a snapshot

1. Find the volume, its snapshots and the Postgres version it runs. Pick the newest snapshot from before the damage.

   ```bash
   fly volumes list -a circvs-db
   fly volumes snapshots list <volume id> -a circvs-db
   fly image show -a circvs-db
   ```

2. Create the copy with the same image and a volume at least as big. It prints a new password once: keep it in a password manager.

   ```bash
   fly postgres create --name circvs-db-restored --org personal --region sjc \
     --snapshot-id <snapshot id> --image-ref flyio/postgres-flex:<tag> \
     --initial-cluster-size 1 --vm-size shared-cpu-1x --vm-memory 256 --volume-size 1
   ```

3. Check that the data is there. A restore whose list of databases has no `circvs` has failed. Each command opens a prompt; piping SQL into it hangs.

   ```bash
   fly postgres connect -a circvs-db-restored -d circvs
   ```

   ```sql
   SET default_transaction_read_only = on;
   SELECT (SELECT count(*) FROM players) AS players, (SELECT count(*) FROM races) AS races, (SELECT count(*) FROM race_results) AS results;
   SELECT kind, count(*) FROM identities GROUP BY kind;
   SELECT max(created_at) FROM players;
   ```

   If `circvs-db` still answers, count its players up to the copy's newest one. The two numbers should match, less any accounts deleted since:

   ```sql
   SELECT count(*) FROM players WHERE created_at <= '<newest in the copy>';
   ```

## In a rehearsal

Stop here and remove the copy. Check the name twice: this can't be undone.

```bash
fly apps destroy circvs-db-restored
```

## In an emergency

The site goes down for a few seconds while its database moves over. Keep `circvs-db` until the restored site has been checked.

1. Save the address of the old database as a second secret, for going back. The address holds a password; this doesn't show it. It needs the site's machine running: if it isn't, skip this step.

   ```bash
   fly ssh console -a circvs -q -C 'printenv DATABASE_URL' | tr -d '\r' | sed 's/^/OLD_DATABASE_URL=/' | fly secrets import --stage -a circvs
   fly secrets list -a circvs
   ```

   `OLD_DATABASE_URL` and `DATABASE_URL` should show the same digest.

2. Point the site at the copy.

   ```bash
   fly secrets unset DATABASE_URL -a circvs --stage
   fly postgres attach circvs-db-restored -a circvs --database-name circvs --database-user circvs_restored --yes
   fly secrets list -a circvs
   ```

   The new user name matters: the copy already has a `circvs` user, and attaching fails if the user exists.

3. Go on only if the list shows `DATABASE_URL` as staged. Without it the site refuses to start, so the deploy fails its health check and the site stays down until the secret is set.

   ```bash
   fly secrets deploy -a circvs
   scripts/smoke.sh
   ```

Check that a finished race from before the snapshot still opens, and say on the News page what was lost. People who deleted their account after the snapshot was taken are back in the copy: delete them again.

### Going back to the old database

Anything played on the copy stays in the copy. This restarts the site:

```bash
fly ssh console -a circvs -q -C 'printenv OLD_DATABASE_URL' | tr -d '\r' | sed 's/^/DATABASE_URL=/' | fly secrets import -a circvs
```

In the rehearsal it took 19 seconds. The site itself was down for about 5 of them, though the test connection took 12 to come back.

`fly postgres attach circvs-db` doesn't work here: Fly refuses a database the app was attached to before, even with a new user name. `fly postgres detach` would clear that, but it deletes the old database's user.

If the address wasn't saved, or the machine won't stay up, make a new user with `fly postgres connect -a circvs-db -d circvs`:

```sql
CREATE ROLE circvs_back LOGIN SUPERUSER PASSWORD '<new password, letters and digits only>';
```

Then run `fly secrets import -a circvs`, type this line, and press Ctrl-D:

```
DATABASE_URL=postgres://circvs_back:<new password>@circvs-db.flycast:5432/circvs?sslmode=disable
```

Once the site has settled on one database, remove the saved address with `fly secrets unset OLD_DATABASE_URL -a circvs --stage`. It goes with the next deploy.

## Rolling back a release

Every release keeps its image, so going back needs no build. Rehearsed on 2026-12-20 from 0.1.9 to 0.1.8 and forward again: each way took 18 seconds, with the site down for 4 to 6. 0.1.8 ran cleanly on the database 0.1.9 had migrated: pages, a finished race and its results opened, and a quick race could be made and stopped.

1. Find the image of the release to go back to, and the commit it was built from. `/health` names the commit of the running one.

   ```bash
   fly releases -a circvs --image
   git log --oneline -- VERSION
   ```

2. Check the migrations added since. Rolling back doesn't undo them: the older code runs on the newer database.

   ```bash
   git diff <old commit> <new commit> -- Sources/App/configure.swift | grep migrations.add
   ```

   Read each one's `prepare`. New tables, and new columns that are optional or have a default, are safe. If one drops, renames or retypes something the older code uses, or adds a required column with no default, don't roll back: fix it in a new release.

3. Take a snapshot, as in [Before a risky change](#before-a-risky-change).

4. Deploy the old image from a checkout of the old commit, so `fly.toml` and the version `smoke.sh` expects match it.

   ```bash
   fly deploy -a circvs --image registry.fly.io/circvs:<tag> --rollback
   scripts/smoke.sh
   ```

   There is no `fly releases rollback`; `--rollback` only marks the release as one. Races under way reload from the database, as in any deploy.

To roll forward, do the same with the newer image and checkout, without `--rollback`. Migrations already done aren't run again.

Features of the newer release stop working until then, but their data stays. From 0.1.9 to 0.1.8 that means the admin page's settings and recovery links, and 0.1.8 decides who is an admin by email domain alone.

## Before a risky change

Take a snapshot by hand first, so a restore loses nothing:

```bash
fly volumes snapshots create <volume id> -a circvs-db
```
