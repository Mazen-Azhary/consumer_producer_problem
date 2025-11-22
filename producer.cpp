// up to 20 producer
// each producer declares live price of commodity (gold,silver,crudeoil,cotton)

// each price follows normal dist (mean , sigmaSquared)
// generate price and share then sleep for an interval and so on
// run producers concurrently through different terminals (not threads)
// cli arguments : commodityName mean(double) sigma(double) sleepInterval(milliseconds) bufferSize(int)

// use clock get time sys call to get real time

#include <iostream>
#include <unistd.h>
#include <sys/shm.h>
#include <sys/sem.h>
#include <map>
#include <time.h>
#include <random>
#include <cstring>
#include <sys/ipc.h>
#include <signal.h> // Add this for kill() function
using namespace std;
// BUFFER
#define MAX_BUFFER_SIZE 100
#define COMMODITY_NAME_LENGTH 15
// Semaphore
#define MUTEX 0
#define EMPTY 1
#define FULL 2
struct PriceEntry
{
    char commodity[COMMODITY_NAME_LENGTH]; // let into fixed size char[] instead of string
    double price;
    time_t timestamp;
};
struct SharedBuffer
{
    int bufferSize; // we can't specify buffer size in runtime but we can use size to specify valid indices from 0 to size-1
    PriceEntry buffer[MAX_BUFFER_SIZE];
    int producerIDX;
    int consumerIDX;
    int count; // current items in buffer
    time_t t; //test consumer heartbeat to avoid having producer with no consumer
};
// Semaphore Functions
void SemWait(int id, int num)
{
    struct sembuf op; // operation calls kernel to perform on semaphore
    op.sem_num = num; // Mutex 0 Empty 1 Full 2
    op.sem_op = -1;   // -ve decrement to wait
    op.sem_flg = 0;   
    int err = semop(id, &op, 1);
    if (err == -1)
    {
        cout << " SemWait operation failed" << endl;
        exit(1);
    }
}
void SemSignal(int id, int num)
{
    struct sembuf op; // operation calls kernel to perform on semaphore
    op.sem_num = num; // Mutex 0 Empty 1 Full 2
    op.sem_op = 1;    //+ve increment to signal

    op.sem_flg = 0; // 0 for operation can't complete immediately
                    // IPC_NOWAIT for non-blocking
                    // SEM_UNDO to undo if process terminates
    int err = semop(id, &op, 1);
    if (err == -1)
    {
        cout << " SemSignal operation failed" << endl;
        exit(1);
    }
}
string getCurrentTime()
{
    struct timespec ti;
    clock_gettime(CLOCK_REALTIME, &ti);
    struct tm *lt = localtime(&ti.tv_sec);
    char time[30];
    strftime(time, 30, "%m/%d/%Y %H:%M:%S", lt);
    char fullTime[40];
    sprintf(fullTime, "[%s.%03ld]", time, ti.tv_nsec / 1000000);
    return string(fullTime);
}
bool is_consumer_running(int sem_id, SharedBuffer* sharedBuffer)
{
    // non-blocking test operation on the semaphore
    struct sembuf op;
    op.sem_num = MUTEX;
    op.sem_op = 0; // test if we can access
    op.sem_flg = IPC_NOWAIT;
    int result = semop(sem_id, &op, 1);
    if (result == -1)
    {
        if (errno == EIDRM)
        {
            // semaphore set removed
            return false;
        }
    }
    time_t noww = time(NULL); 
    time_t lastConsumerHeartBeat = sharedBuffer->t;
    if (abs(noww - lastConsumerHeartBeat) > 5) {  // no heartbeat for 5 secs 
        cout << "no consumer running , closing producer" << endl;
        return false;
    }
    return true;
}
void logMessage(const string &commodity, const string &message)
{
    cout << getCurrentTime() << " " << commodity << ": " << message << endl;
}
int main(int argc, char *argv[])
{
    if (argc < 5)
    {
        cout << "less than 5 args (name,mean,sd,sleepintrvl,bfrsize), retry" << endl;
        return 1;
    }
    double mean, sigma;
    int sleeppIntervall, bSize;
    string commodityyNamee;
    try
    {
        commodityyNamee = argv[1]; // argv[0] is program name, argv[1] is first actual argument
        mean = stod(argv[2]);    // convert string to double
        sigma = stod(argv[3]);
        sleeppIntervall = stoi(argv[4]); // convert string to integer
        bSize = stoi(argv[5]);
    }
    catch (const exception &e)
    {
        cout << "invalid arguments" << e.what() << endl;
        return 1;
    }

    if (mean <= 0)
    {
        cout << "mean must +ve" << endl;
        return 1;
    }
    if (sigma < 0)
    {
        cout << "sigma must be non negative" << endl;
        return 1;
    }

    if (sleeppIntervall <= 0){cout << "sleepInterval must be +ve" << endl;
        return 1;
    }
    else if (sleeppIntervall > 4000)
    { 
        cout << "sleep interval too large , setting to 4 secs" << endl;
        sleeppIntervall = 4000;
    }

    // generate keys
    key_t memKey = ftok("/tmp", 'm');
    key_t semKey = ftok("/tmp", 's');
    // get existing shared memory
    int memKeyid = shmget(memKey, sizeof(SharedBuffer), 0666); //0666 : everyone can r/w
    if (memKeyid == -1)
    {
        cout << "failed to access shared memory" << endl;
        return 1;
    }
    // existing shared memory
    SharedBuffer *sharedBuffer = (SharedBuffer *)shmat(memKeyid, NULL, 0);
    if (sharedBuffer == (void *)-1)
    {
        cout << "failed to attach shared memory" << endl;
        return 1;
    }
    // get existing semaphores
    int semid = semget(semKey, 0, 0); // get existing , fail with error if not exist
    if (semid == -1)
    {
        cout << "failed to access semaphores" << endl;
        return 1;
    }
    if (sharedBuffer->bufferSize != bSize)
    {
        cout << "sorry the buffer size of producer must be same as consumer, setting producer bfr size to consumer bfr size" << endl;
        cout << sharedBuffer->bufferSize << endl;
        bSize = sharedBuffer->bufferSize; // use consumer's size
    }
    
    // random number generator for normal distribution
    random_device rd;
    mt19937 generator(rd());//mersene twister for rand num gen
    normal_distribution<double> distribution(mean, sigma);
    logMessage(commodityyNamee, "Producer started");
    while (is_consumer_running(semid, sharedBuffer))
    {
        // generate new price
    double newPrice = distribution(generator);
    if (newPrice < 0){
    newPrice = 1; //disallow negative prices
    // cout << "disallow -ve prive , setting to 1$" << endl;    
    } 
        
        logMessage(commodityyNamee, "generating a new value " + to_string(newPrice));
        logMessage(commodityyNamee, "trying to get mutex on shared buffer");
        
        // wait on semaphores
        SemWait(semid, EMPTY);
        SemWait(semid, MUTEX);
        // critical section
        PriceEntry &entry = sharedBuffer->buffer[sharedBuffer->producerIDX];
        strncpy(entry.commodity, commodityyNamee.c_str(), COMMODITY_NAME_LENGTH - 1);
        entry.commodity[COMMODITY_NAME_LENGTH - 1] = '\0';
        entry.price = newPrice;
        entry.timestamp = time(nullptr);
        sharedBuffer->producerIDX = (sharedBuffer->producerIDX + 1) % sharedBuffer->bufferSize;
        sharedBuffer->count++;
        logMessage(commodityyNamee, "placing " + to_string(newPrice) + " on shared buffer");
        
        // signal and release mutex
        SemSignal(semid, MUTEX);
        SemSignal(semid, FULL);
        // sleep
        logMessage(commodityyNamee, "sleeping for " + to_string(sleeppIntervall) + " ms");
        usleep(sleeppIntervall * 1000); //usleep takes microsecs not milli
    }
    // detach shared memory
    shmdt(sharedBuffer);
    return 0;
}