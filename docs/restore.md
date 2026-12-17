# Restoring the database

The live database is `circvs-db`, one unmanaged Fly Postgres machine with a 1 GB volume. Fly takes a snapshot of the volume every day and keeps five days of them, so a restore can lose up to a day of races. Fly's support doesn't cover unmanaged Postgres.

Not rehearsed yet. Note the date and how long it took here when it has been.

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

3. Check that the data is there. `\l` lists the databases; a restore that shows only `postgres` and the templates has failed.

   ```bash
   fly postgres connect -a circvs-db-restored
   ```

   ```sql
   \l
   \c circvs
   SELECT (SELECT count(*) FROM players) AS players, (SELECT count(*) FROM races) AS races, (SELECT max(created_at) FROM races) AS newest;
   ```

   Compare with the same query on `circvs-db` if that still answers. The copy should be behind by no more than the snapshot's age.

## In a rehearsal

Stop here and remove the copy. Check the name twice: this can't be undone.

```bash
fly apps destroy circvs-db-restored
```

## In an emergency

The site goes down while its database moves over. Keep `circvs-db` until the restored site has been checked.

```bash
fly secrets unset DATABASE_URL -a circvs --stage
fly postgres attach circvs-db-restored -a circvs --database-name circvs --database-user circvs_restored --yes
fly secrets deploy -a circvs
scripts/smoke.sh
```

The new user name matters: the copy already has a `circvs` user, and attaching fails if the user exists. `fly postgres detach` would do the first step too, but it deletes the old database's user, which makes going back harder.

Check that a finished race from before the snapshot still opens, and say on the News page what was lost. People who deleted their account after the snapshot was taken are back in the copy: delete them again.

## Before a risky change

Take a snapshot by hand first, so a restore loses nothing:

```bash
fly volumes snapshots create <volume id> -a circvs-db
```
