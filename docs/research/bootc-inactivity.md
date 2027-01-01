# GitHub Actions inactivity and bootc publication

## Observed on 2027-01-01

The [repository metadata](https://api.github.com/repos/eth0lo/bootc-gnome) identifies a public repository with default branch `main`. The [workflow API](https://api.github.com/repos/eth0lo/bootc-gnome/actions/workflows/build-image.yml) reported `disabled_inactivity`. The [latest observed run](https://github.com/eth0lo/bootc-gnome/actions/runs/50297108305) was a successful scheduled run on December 18, 2026. That run does not establish current health. The API state alone cannot establish the exact time or event that started the inactivity clock.

The [checked workflow](https://github.com/eth0lo/bootc-gnome/blob/d56e46826d97a6c05d929dfd644ab575cfaee5f7/.github/workflows/build-image.yml) combines the daily 06:17 UTC schedule, pushes to main and manual dispatch. Every successful build currently pushes both tags. There is no dry run in this revision.

## Recovery options

GitHub [disables scheduled workflows](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/disable-and-enable-workflows) in public repositories after 60 days of repository inactivity. Disablement applies to the workflow. Treat all three triggers as unavailable until active. Existing runs can finish. Do not rely on a routine push, a dispatch or a successful scheduled run to reset inactivity.

After explicit production approval, a maintainer can use **Enable workflow** in Actions, run `gh workflow enable build-image.yml -R eth0lo/bootc-gnome`, or use the [enable endpoint](https://docs.github.com/en/rest/actions/workflows#enable-a-workflow) with Actions write permission. GitHub also documents [reactivation by a writer changing the cron expression](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule), which changes the schedule actor. Avoid editing the approved schedule as a workaround.

Verify the workflow state is active. Enabling and [manually dispatching a run](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow) are separate operations. A manual run on main can test the publisher but cannot prove either automatic trigger. Collect separate successful schedule and eligible push runs, then verify registry evidence for a changed image.

## Independent observation

From outside this repository's scheduler, poll [workflow state](https://docs.github.com/en/rest/actions/workflows#get-a-workflow) and [workflow runs](https://docs.github.com/en/rest/actions/workflow-runs#list-workflow-runs-for-a-workflow). Track event, branch, revision, run identity, conclusion and time. Flag disablement, failed checks and unreadable API responses separately. A second scheduled workflow here shares the same inactivity risk.

Under the [agreed monitoring policy](https://github.com/eth0lo/bootc-gnome/issues/26), alert after 48 hours without a completed successful comparison. Require explicit evidence of verified publication or confirmed equality. Neither a filtered documentation push nor a generic green job establishes that comparison. Track scheduled events separately so manual checks cannot conceal a broken schedule. Image age can grow indefinitely during healthy unchanged checks. The monitor can remain read-only while a maintainer controls recovery.
