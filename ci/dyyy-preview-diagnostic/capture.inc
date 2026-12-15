/* Test transport only: product sampling, first-reason and formatter remain real. */
static DYYYPreviewDiagRecord d28Records[192];
static char d28Lines[192][DYYY_PREVIEW_DIAG_LINE_CAP];
static unsigned d28RecordCount,d28TotalRecords,d28CaptureErrors,d28CaseCount;
static DYYYPreviewDiagBatch d28Queued[2],d28Working[2];static unsigned d28QueueCount,d28WorkCount;
static void D28Work(DYYYPreviewDiagBatch batch){
 if(d28WorkCount>=2){d28CaptureErrors++;return;}d28Working[d28WorkCount++]=batch;
}
static void D28OutputCopies(void){
 unsigned n=d28WorkCount;d28WorkCount=0;
 for(unsigned i=0;i<n;i++)DYYYPreviewDiagOutput(d28Working[i]);
}
static unsigned d28LastBatch,d28LastSeen,d28LastTimeValid;static double d28LastTime;
static void D28Sink(const DYYYPreviewDiagBatch *b,const DYYYPreviewDiagRecord *r,const char *line){
 if(d28RecordCount>=192){d28CaptureErrors++;return;}
 size_t n=strlen(line);if(n>=DYYY_PREVIEW_DIAG_LINE_CAP){d28CaptureErrors++;return;}
 d28Records[d28RecordCount]=*r;memcpy(d28Lines[d28RecordCount],line,n+1);d28RecordCount++;d28TotalRecords++;
 d28LastBatch=b->batch_id;d28LastSeen=b->roots_seen;d28LastTimeValid=b->time_valid;d28LastTime=b->sample_time;
 fprintf(stderr,"D28_RECORD %s\n",line);
}
static void D28Enqueue(DYYYPreviewDiagBatch batch){
 if(d28QueueCount>=2){d28CaptureErrors++;return;}
 d28Queued[d28QueueCount++]=batch;
}
static void D28DeliverCopies(void){
 unsigned n=d28QueueCount;d28QueueCount=0;
 for(unsigned i=0;i<n;i++)DYYYPreviewDiagDeliver(d28Queued[i]);
}
static void D28Prepare(int enabled){
 if(DYYYPreviewDiagCurrent()||gDYYYPreviewDiagBudget.pending||d28QueueCount||d28WorkCount){d28CaptureErrors++;return;}
 DYYYPreviewDiagTestReset();gDYYYPreviewDiagTestEnabled=enabled;gDYYYPreviewDiagTestTime=12.5;gDYYYPreviewDiagTestSink=D28Sink;
 d28RecordCount=0;d28LastBatch=d28LastSeen=d28LastTimeValid=0;d28LastTime=0;
}
static DYYYPreviewDiagRecord *D28Find(unsigned reason){
 for(unsigned i=0;i<d28RecordCount;i++)if(d28Records[i].reason==reason)return &d28Records[i];return NULL;
}
static void D28PrintCapture(void){fprintf(stderr,"D28_CAPTURE records=%u errors=%u pending=%u batches=%u\n",d28RecordCount,d28CaptureErrors,gDYYYPreviewDiagBudget.pending,gDYYYPreviewDiagBudget.batches);}
