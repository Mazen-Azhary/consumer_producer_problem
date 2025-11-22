#include <iostream>
#include <iomanip>
#include <unistd.h>
#include <sys/shm.h>
#include <sys/sem.h>
#include <signal.h>
#include <map>
#include <cstring>

using namespace std;
void disDashboard(map<string, struct CommodityData> &c);
// Semaphore
#define MUTEX 0
#define EMPTY 1
#define FULL 2
// BUFFER
#define MAX_BUFFER_SIZE 100
#define MAX_COMMODITIES 11
#define COMMODITY_NAME_LENGTH 15
const string COMMODITIES[MAX_COMMODITIES] = {
    "ALUMINIUM", "COPPER", "COTTON", "CRUDEOIL", "GOLD",
    "LEAD", "MENTHAOIL", "NATURALGAS", "NICKEL", "SILVER", "ZINC"};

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
struct CommodityData
{
    double currentPrice;
    double last5Prices[5]; 
    int priceCount;
    double previousAverage;
};

SharedBuffer *sharedBuffer = nullptr;
int memKeyid = -1;
int semid = -1;
// Semaphore Functions
void SemWait(const int id,const int num)
{

    struct sembuf op; // operation calls kernel to perform on semaphore

    op.sem_num = num; // Mutex 0 Empty 1 Full 2
    op.sem_op = -1;   // -ve decrement to wait
    op.sem_flg = 0;   //

    int err = semop(id, &op, 1);
    if (err == -1)
    {
        cout << " SemWait operation failed" << endl;
        exit(1);
    }
}
void SemSignal(const int id,const int num)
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
void cleanup_resources()
{
    cout << "\n cleaning up" << endl;
    // detach shared memory
    if (sharedBuffer != nullptr)
    {
        shmdt(sharedBuffer);
        cout << "detach shared memory" << endl;
    }
    // remove shared memory
    if (memKeyid != -1)
    {
        shmctl(memKeyid, IPC_RMID, NULL);
        cout << "remove shared memory" << endl;
    }
    // remove semaphores
    if (semid != -1)
    {
        semctl(semid, 0, IPC_RMID);
        cout << "remove semaphores" << endl;
    }
    cout << "cleanup complete" << endl;
}

void signal_handler(int signum)
{
    cleanup_resources();
    exit(0);
}
void cleanup_old_ipc()
{
    key_t memKey  = ftok("/tmp", 'm');
    key_t semKey = ftok("/tmp", 's');

    // remove old shared memory
    int old_shm_id = shmget(memKey, 0, 0666);
    if (old_shm_id != -1)
    {
        shmctl(old_shm_id, IPC_RMID, NULL);
        cout << "removed old shared memory" << endl;
    }

    // remove old semaphores
    int old_semid = semget(semKey, 0, 0);
    if (old_semid != -1)
    {
        semctl(old_semid, 0, IPC_RMID);
        cout << "removed old semaphores" << endl;
    }
}

int main(int argc, char *argv[])
{
    signal(SIGINT, signal_handler);  // Ctrl+C
    signal(SIGTERM, signal_handler); // kill command

    // check buffer size
    if (argc != 2)
    {
        cout << "should 2 arguments" << endl;
        return 1;
    }
    int bSize;
    try
    {
        // buffer size
        bSize = atoi(argv[1]);
    }
    catch (const exception &e)
    {
        cout << "error" << e.what() << endl;
        return 1;
    }
    if (bSize <= 0 || bSize > MAX_BUFFER_SIZE)
    {
        cout << "buffer size must be from 1 to 100 , setting to 100" << endl;
        bSize=100;
        sleep(2);
        // return 1;
    }

    cleanup_old_ipc();

    // generate keys to access the same shared memory
    key_t memKey = ftok("/tmp", 'm'); // key for shared memory
    key_t semKey = ftok("/tmp", 's'); // key for semaphore

    if (memKey == -1 || semKey == -1)
    {
        cout << "ftok failed" << endl;
        return 1;
    }

    memKeyid = shmget(memKey, sizeof(SharedBuffer), IPC_CREAT | 0666); // open shared memory , r and w

    if (memKeyid == -1)
    {
        cout << "failed to access shared memory" << endl;
        return 1;
    }

    sharedBuffer = (SharedBuffer *)shmat(memKeyid, NULL, 0);
    if (sharedBuffer == (void *)-1)
    {
        cout << "failed to attach shared memory" << endl;
        return 1;
    }
    sharedBuffer->bufferSize = bSize; // specify valid bounds in runtime
    sharedBuffer->producerIDX = 0;
    sharedBuffer->consumerIDX = 0;
    sharedBuffer->count = 0;
    sharedBuffer->t = time(NULL);

    for (int i = 0; i < bSize; ++i)
    {
        sharedBuffer->buffer[i].price = 0.0;
        sharedBuffer->buffer[i].commodity[0] = '\0';
        sharedBuffer->buffer[i].timestamp = 0;
    }

    semid = semget(semKey, 3, IPC_CREAT | 0666); // 3 semaphores  mutex , empty , full
    if (semid == -1)
    {
        cout << "failed to access semaphore" << endl;
        cleanup_resources();
        return 1;
    }

    // initialize semaphores (check for errors)
    if (semctl(semid, MUTEX, SETVAL, 1) == -1 ||
        semctl(semid, EMPTY, SETVAL, bSize) == -1 ||
        semctl(semid, FULL, SETVAL, 0) == -1)
    {
        cout << "semaphore initialization failed" << endl;
        cleanup_resources();
        return 1;
    }

    map<string, CommodityData> c;
    // commodity name and its data initialization
    for (int i = 0; i < MAX_COMMODITIES; i++)
    {
        CommodityData dataOfCurrency;
        dataOfCurrency.currentPrice = 0;
        dataOfCurrency.priceCount = 0;
        dataOfCurrency.previousAverage = 0;

        // 5 last prices
        for (int d = 0; d < 5; d++)
        {
            dataOfCurrency.last5Prices[d] = 0;
        }
        // insert currency data
        c[COMMODITIES[i]] = dataOfCurrency;
    }

    disDashboard(c);
    fflush(stdout);

    int tcount = 0;

    while (true)
    {
        if (tcount++ % 10 == 0)//update heartbeat each 10 iterations to indicate consumer not dead
        {
            sharedBuffer->t = time(NULL);
        }
        // wait for buffer to have items
        SemWait(semid, FULL);

        // wait for exclusive access to buffer
        SemWait(semid, MUTEX);

        // consume , critical section
        PriceEntry e = sharedBuffer->buffer[sharedBuffer->consumerIDX];
        sharedBuffer->consumerIDX = (sharedBuffer->consumerIDX + 1) % sharedBuffer->bufferSize; // for circular buffer
        sharedBuffer->count--;
        if (sharedBuffer->count < 0)
        {
            cout << "negative count invariant breach" << endl;
            sharedBuffer->count = 0; // defensive recover
        }

        // back to 1 , give up critical section
        SemSignal(semid, MUTEX);

        SemSignal(semid, EMPTY);

        // update data
        string commoName(e.commodity);

        if (c.find(commoName) != c.end())
        {
            CommodityData &d = c[commoName];
            d.currentPrice = e.price;

            int index = d.priceCount % 5;
            d.last5Prices[index] = e.price;
            d.priceCount++;
        }

        // dashboard
        disDashboard(c);
        // sleep 5ms
        fflush(stdout);
        usleep(5000);
    }

    return 0;
}
void disDashboard(map<string, CommodityData> &c)
{
    printf("\033[H\033[J");

    cout << "+-----------------+---------------+----------------+" << endl;
    cout << "|   Currency      |   Price       |  AvgPrice      |" << endl;
    cout << "+-----------------+---------------+----------------+" << endl;

    for (int i = 0; i < MAX_COMMODITIES; i++)
    {
        string name = COMMODITIES[i];
        CommodityData &d = c[name];

        // calc average 5 prices
        int count = (d.priceCount < 5 ? d.priceCount : 5);
        double sum = 0;
        for (int x = 0; x < count; x++)
            sum += d.last5Prices[x];
        double avg = (count > 0 ? sum / count : 0.0);

        // price direction
        string priceDir = " ";
        string priceColor = "\033[38;5;30m";

        if (d.priceCount > 1)
        {
            // compare current price with the last price
            double lastPrice = d.last5Prices[0];
            if (d.currentPrice > lastPrice)
            {
                priceDir = "↑";
                priceColor = "\033[32m"; // green
            }
            else if (d.currentPrice < lastPrice)
            {
                priceDir = "↓";
                priceColor = "\033[31m"; // red
            }
        }

        string avgDir = " ";
        string avgColor = "\033[38;5;30m";

        if (d.priceCount > 1)
        {
            if (avg > d.previousAverage)
            {
                avgDir = "↑";
                avgColor = "\033[32m"; // green
            }
            else if (avg < d.previousAverage)
            {
                avgDir = "↓";
                avgColor = "\033[31m"; // red
            }
        }

        cout << "| " << left << setw(15) << name << " | ";

        // curr price
        cout << priceColor << right << setw(10) << fixed << setprecision(2)
             << d.currentPrice << " " << priceDir << "\033[0m  | ";

        // avg Price with color and arrow
        cout << avgColor << right << setw(10) << fixed << setprecision(2)
             << avg << " " << avgDir << "\033[0m   |" << endl;

        // for next iteration
        d.previousAverage = avg;
    }

    cout << "+-----------------+---------------+----------------+" << endl;
}